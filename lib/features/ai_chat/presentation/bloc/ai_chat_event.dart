import 'package:flutter/foundation.dart';
import '../../domain/entities/chat_message_entity.dart';
import '../../ai_engine_manager.dart';

@immutable
abstract class AIChatEvent {}

class InitializeAIChatEvent extends AIChatEvent {
  final String userUid;

  InitializeAIChatEvent(this.userUid);
}

class SendMessageEvent extends AIChatEvent {
  final String message;
  final String? anonymousId;
  final String? district;

  SendMessageEvent({required this.message, this.anonymousId, this.district});
}

class StreamChunkReceivedEvent extends AIChatEvent {
  final ChatMessageEntity message;

  StreamChunkReceivedEvent(this.message);
}

class EngineStatusChangedEvent extends AIChatEvent {
  final ConnectionStateMode statusMode;

  EngineStatusChangedEvent(this.statusMode);
}

class RetryConnectionEvent extends AIChatEvent {}
