import 'package:cloud_firestore/cloud_firestore.dart';
import '../../domain/entities/chat_message_entity.dart';
import '../models/chat_message_model.dart';

class AIFirestoreDataSource {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> saveMessage({
    required String userUid,
    required ChatMessageEntity message,
  }) async {
    try {
      final model = ChatMessageModel(
        id: message.id,
        role: message.role,
        content: message.content,
        timestamp: message.timestamp,
        engine: message.engine,
      );

      await _firestore
          .collection('users')
          .doc(userUid)
          .collection('ai_chat')
          .doc('conversation')
          .collection('messages')
          .doc(message.id)
          .set(model.toFirestore(), SetOptions(merge: true));
    } catch (_) {}
  }

  Stream<List<ChatMessageEntity>> getChatHistoryStream(String userUid) {
    return _firestore
        .collection('users')
        .doc(userUid)
        .collection('ai_chat')
        .doc('conversation')
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ChatMessageModel.fromFirestore(doc))
              .toList(),
        );
  }
}
