import '../entities/chat_message_entity.dart';

abstract class AIRepository {
  Stream<ChatMessageEntity> sendStreamedMessage({
    required String message,
    required AIEngineMode engineMode,
    String? anonymousId,
    String? district,
  });

  Future<void> saveMessageToFirestore({
    required String userUid,
    required ChatMessageEntity message,
  });

  Stream<List<ChatMessageEntity>> getChatHistoryStream(String userUid);
}
