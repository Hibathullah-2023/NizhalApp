import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../ai_engine_manager.dart';
import '../../domain/entities/chat_message_entity.dart';
import '../../domain/usecases/send_chat_message_usecase.dart';
import '../../domain/usecases/get_chat_history_usecase.dart';
import 'ai_chat_event.dart';
import 'ai_chat_state.dart';

class AIChatBloc extends Bloc<AIChatEvent, AIChatState> {
  final AIEngineManager _engineManager;
  final SendChatMessageUseCase _sendChatMessageUseCase;
  final GetChatHistoryUseCase _getChatHistoryUseCase;

  StreamSubscription? _historySubscription;
  StreamSubscription? _statusSubscription;
  StreamSubscription? _streamMsgSubscription;

  String? _currentUserUid;

  AIChatBloc({
    required AIEngineManager engineManager,
    required SendChatMessageUseCase sendChatMessageUseCase,
    required GetChatHistoryUseCase getChatHistoryUseCase,
  }) : _engineManager = engineManager,
       _sendChatMessageUseCase = sendChatMessageUseCase,
       _getChatHistoryUseCase = getChatHistoryUseCase,
       super(AIChatState.initial()) {
    on<InitializeAIChatEvent>(_onInitialize);
    on<SendMessageEvent>(_onSendMessage);
    on<StreamChunkReceivedEvent>(_onStreamChunkReceived);
    on<EngineStatusChangedEvent>(_onEngineStatusChanged);
    on<RetryConnectionEvent>(_onRetryConnection);

    _statusSubscription = _engineManager.statusStream.listen((status) {
      add(EngineStatusChangedEvent(status));
    });
  }

  Future<void> _onInitialize(
    InitializeAIChatEvent event,
    Emitter<AIChatState> emit,
  ) async {
    _currentUserUid = event.userUid;
    await _engineManager.initialize();

    emit(
      state.copyWith(
        connectionStatus: _engineManager.statusMode,
        activeEngine: _engineManager.activeMode,
      ),
    );

    // Listen to Firestore chat history
    _historySubscription?.cancel();
    _historySubscription = _getChatHistoryUseCase.execute(event.userUid).listen(
      (history) {
        if (history.isNotEmpty) {
          emit(state.copyWith(messages: history));
        }
      },
    );
  }

  void _onEngineStatusChanged(
    EngineStatusChangedEvent event,
    Emitter<AIChatState> emit,
  ) {
    emit(
      state.copyWith(
        connectionStatus: event.statusMode,
        activeEngine: _engineManager.activeMode,
      ),
    );
  }

  Future<void> _onRetryConnection(
    RetryConnectionEvent event,
    Emitter<AIChatState> emit,
  ) async {
    emit(state.copyWith(connectionStatus: ConnectionStateMode.reconnecting));
    await _engineManager.attemptBackendConnection();
  }

  Future<void> _onSendMessage(
    SendMessageEvent event,
    Emitter<AIChatState> emit,
  ) async {
    final userMsg = ChatMessageEntity(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      role: ChatSenderRole.user,
      content: event.message,
      timestamp: DateTime.now(),
      engine: _engineManager.activeMode,
    );

    final updatedMessages = List<ChatMessageEntity>.from(state.messages)
      ..add(userMsg);
    emit(
      state.copyWith(
        messages: updatedMessages,
        isTyping: true,
        errorMessage: null,
      ),
    );

    // Save user message to Firestore
    if (_currentUserUid != null) {
      _sendChatMessageUseCase.saveToHistory(
        userUid: _currentUserUid!,
        message: userMsg,
      );
    }

    _streamMsgSubscription?.cancel();
    _streamMsgSubscription = _sendChatMessageUseCase
        .execute(
          message: event.message,
          engineMode: _engineManager.activeMode,
          anonymousId: event.anonymousId,
          district: event.district,
        )
        .listen(
          (msgChunk) {
            add(StreamChunkReceivedEvent(msgChunk));
          },
          onError: (error) {
            emit(
              state.copyWith(
                isTyping: false,
                errorMessage: 'AI engine error. Retrying fallback...',
              ),
            );
          },
        );
  }

  void _onStreamChunkReceived(
    StreamChunkReceivedEvent event,
    Emitter<AIChatState> emit,
  ) {
    final aiMsg = event.message;
    final currentList = List<ChatMessageEntity>.from(state.messages);

    final existingIndex = currentList.indexWhere((m) => m.id == aiMsg.id);
    if (existingIndex != -1) {
      currentList[existingIndex] = aiMsg;
    } else {
      currentList.add(aiMsg);
    }

    final isDone = !aiMsg.isStreaming;
    emit(state.copyWith(messages: currentList, isTyping: !isDone));

    if (isDone && _currentUserUid != null) {
      _sendChatMessageUseCase.saveToHistory(
        userUid: _currentUserUid!,
        message: aiMsg,
      );
    }
  }

  @override
  Future<void> close() {
    _historySubscription?.cancel();
    _statusSubscription?.cancel();
    _streamMsgSubscription?.cancel();
    _engineManager.dispose();
    return super.close();
  }
}
