enum ChatSenderRole { user, ai }

enum AIEngineMode { rag, gemini }

class ChatMessageEntity {
  final String id;
  final ChatSenderRole role;
  final String content;
  final DateTime timestamp;
  final AIEngineMode engine;
  final bool isStreaming;

  const ChatMessageEntity({
    required this.id,
    required this.role,
    required this.content,
    required this.timestamp,
    required this.engine,
    this.isStreaming = false,
  });

  ChatMessageEntity copyWith({
    String? id,
    ChatSenderRole? role,
    String? content,
    DateTime? timestamp,
    AIEngineMode? engine,
    bool? isStreaming,
  }) {
    return ChatMessageEntity(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      timestamp: timestamp ?? this.timestamp,
      engine: engine ?? this.engine,
      isStreaming: isStreaming ?? this.isStreaming,
    );
  }
}
