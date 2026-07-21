import 'dart:async';
import '../../../../services/gemini_chat_service.dart';
import '../../domain/entities/chat_message_entity.dart';

/// Gemini AI Fallback Data Source delegating to GeminiChatService.
class AIGeminiDataSource {
  final GeminiChatService _geminiChatService;

  AIGeminiDataSource([GeminiChatService? geminiChatService])
    : _geminiChatService = geminiChatService ?? GeminiChatService();

  Stream<ChatMessageEntity> streamMessage({
    required String message,
    String? district,
  }) async* {
    final msgId = 'gemini_${DateTime.now().millisecondsSinceEpoch}';

    final prompt = district != null && district.isNotEmpty
        ? '[District: $district] $message'
        : message;

    final responseText = await _geminiChatService.sendMessage(prompt);

    yield ChatMessageEntity(
      id: msgId,
      role: ChatSenderRole.ai,
      content: responseText,
      timestamp: DateTime.now(),
      engine: AIEngineMode.gemini,
      isStreaming: false,
    );
  }
}
