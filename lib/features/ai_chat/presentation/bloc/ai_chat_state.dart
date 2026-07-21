import 'package:flutter/foundation.dart';
import '../../domain/entities/chat_message_entity.dart';
import '../../ai_engine_manager.dart';

@immutable
class AIChatState {
  final List<ChatMessageEntity> messages;
  final bool isTyping;
  final ConnectionStateMode connectionStatus;
  final AIEngineMode activeEngine;
  final String? errorMessage;

  const AIChatState({
    required this.messages,
    required this.isTyping,
    required this.connectionStatus,
    required this.activeEngine,
    this.errorMessage,
  });

  factory AIChatState.initial() {
    return AIChatState(
      messages: [
        ChatMessageEntity(
          id: 'welcome',
          role: ChatSenderRole.ai,
          content:
              'Hello! I am your Nizhal Rehabilitation Assistant. I am here to listen, support, and share information on substance abuse recovery. How can I help you today?',
          timestamp: DateTime.now(),
          engine: AIEngineMode.rag,
        ),
      ],
      isTyping: false,
      connectionStatus: ConnectionStateMode.usingOfflineGemini,
      activeEngine: AIEngineMode.gemini,
    );
  }

  AIChatState copyWith({
    List<ChatMessageEntity>? messages,
    bool? isTyping,
    ConnectionStateMode? connectionStatus,
    AIEngineMode? activeEngine,
    String? errorMessage,
  }) {
    return AIChatState(
      messages: messages ?? this.messages,
      isTyping: isTyping ?? this.isTyping,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      activeEngine: activeEngine ?? this.activeEngine,
      errorMessage: errorMessage,
    );
  }
}
