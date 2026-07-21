import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/entities/chat_message_entity.dart';

class ChatMessageModel extends ChatMessageEntity {
  const ChatMessageModel({
    required super.id,
    required super.role,
    required super.content,
    required super.timestamp,
    required super.engine,
    super.isStreaming,
  });

  factory ChatMessageModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final roleStr = data['role'] as String? ?? 'ai';
    final engineStr = data['engine'] as String? ?? 'RAG';
    final timestampVal = data['timestamp'];

    DateTime ts = DateTime.now();
    if (timestampVal is Timestamp) {
      ts = timestampVal.toDate();
    } else if (timestampVal is int) {
      ts = DateTime.fromMillisecondsSinceEpoch(timestampVal);
    }

    return ChatMessageModel(
      id: doc.id,
      role: roleStr == 'user' ? ChatSenderRole.user : ChatSenderRole.ai,
      content: data['content'] as String? ?? '',
      timestamp: ts,
      engine: engineStr.toUpperCase() == 'GEMINI'
          ? AIEngineMode.gemini
          : AIEngineMode.rag,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'role': role == ChatSenderRole.user ? 'user' : 'ai',
      'content': content,
      'timestamp': Timestamp.fromDate(timestamp),
      'engine': engine == AIEngineMode.gemini ? 'Gemini' : 'RAG',
      'backend': engine == AIEngineMode.gemini
          ? 'Gemini API'
          : 'FastAPI LangChain RAG',
    };
  }
}
