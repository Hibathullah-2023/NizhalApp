import '../entities/chat_message_entity.dart';
import '../repositories/ai_repository.dart';

class SendChatMessageUseCase {
  final AIRepository _repository;

  SendChatMessageUseCase(this._repository);

  Stream<ChatMessageEntity> execute({
    required String message,
    required AIEngineMode engineMode,
    String? anonymousId,
    String? district,
  }) {
    return _repository.sendStreamedMessage(
      message: message,
      engineMode: engineMode,
      anonymousId: anonymousId,
      district: district,
    );
  }

  Future<void> saveToHistory({
    required String userUid,
    required ChatMessageEntity message,
  }) {
    return _repository.saveMessageToFirestore(
      userUid: userUid,
      message: message,
    );
  }
}
