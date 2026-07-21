import 'dart:async';
import '../../domain/entities/chat_message_entity.dart';
import '../../domain/repositories/ai_repository.dart';
import '../datasources/ai_websocket_datasource.dart';
import '../datasources/ai_gemini_datasource.dart';
import '../datasources/ai_firestore_datasource.dart';

class AIRepositoryImpl implements AIRepository {
  final AIWebSocketDataSource _webSocketDataSource;
  final AIGeminiDataSource _geminiDataSource;
  final AIFirestoreDataSource _firestoreDataSource;

  AIRepositoryImpl({
    required AIWebSocketDataSource webSocketDataSource,
    required AIGeminiDataSource geminiDataSource,
    required AIFirestoreDataSource firestoreDataSource,
  }) : _webSocketDataSource = webSocketDataSource,
       _geminiDataSource = geminiDataSource,
       _firestoreDataSource = firestoreDataSource;

  @override
  Stream<ChatMessageEntity> sendStreamedMessage({
    required String message,
    required AIEngineMode engineMode,
    String? anonymousId,
    String? district,
  }) {
    if (engineMode == AIEngineMode.rag) {
      return _webSocketDataSource.streamMessage(
        message: message,
        anonymousId: anonymousId,
        district: district,
      );
    } else {
      return _geminiDataSource.streamMessage(
        message: message,
        district: district,
      );
    }
  }

  @override
  Future<void> saveMessageToFirestore({
    required String userUid,
    required ChatMessageEntity message,
  }) {
    return _firestoreDataSource.saveMessage(userUid: userUid, message: message);
  }

  @override
  Stream<List<ChatMessageEntity>> getChatHistoryStream(String userUid) {
    return _firestoreDataSource.getChatHistoryStream(userUid);
  }
}
