import '../entities/chat_message_entity.dart';
import '../repositories/ai_repository.dart';

class GetChatHistoryUseCase {
  final AIRepository _repository;

  GetChatHistoryUseCase(this._repository);

  Stream<List<ChatMessageEntity>> execute(String userUid) {
    return _repository.getChatHistoryStream(userUid);
  }
}
