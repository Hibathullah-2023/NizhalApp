import 'dart:async';
import '../../../../core/network/websocket_service.dart';
import '../../domain/entities/chat_message_entity.dart';

class AIWebSocketDataSource {
  final WebSocketService _webSocketService;

  AIWebSocketDataSource(this._webSocketService);

  Stream<ChatMessageEntity> streamMessage({
    required String message,
    String? anonymousId,
    String? district,
  }) {
    final controller = StreamController<ChatMessageEntity>();
    StringBuffer currentContent = StringBuffer();
    final msgId = 'msg_${DateTime.now().millisecondsSinceEpoch}';

    _webSocketService.onChunkReceived = (chunk, intent) {
      currentContent.write(chunk);
      controller.add(
        ChatMessageEntity(
          id: msgId,
          role: ChatSenderRole.ai,
          content: currentContent.toString(),
          timestamp: DateTime.now(),
          engine: AIEngineMode.rag,
          isStreaming: true,
        ),
      );
    };

    _webSocketService.onDone = () {
      controller.add(
        ChatMessageEntity(
          id: msgId,
          role: ChatSenderRole.ai,
          content: currentContent.toString(),
          timestamp: DateTime.now(),
          engine: AIEngineMode.rag,
          isStreaming: false,
        ),
      );
      controller.close();
    };

    _webSocketService.onError = (err) {
      if (!controller.isClosed) {
        controller.addError(err);
        controller.close();
      }
    };

    try {
      _webSocketService.sendMessage(
        message: message,
        anonymousId: anonymousId,
        district: district,
      );
    } catch (e) {
      if (!controller.isClosed) {
        controller.addError(e);
        controller.close();
      }
    }

    return controller.stream;
  }
}
