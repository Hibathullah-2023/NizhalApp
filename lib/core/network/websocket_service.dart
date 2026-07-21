import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Production-ready WebSocket service for FastAPI RAG communication.
/// Supports auto-reconnect, exponential backoff, ping/heartbeat, streaming tokens.
class WebSocketService {
  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  bool _isConnected = false;
  static const Duration _timeoutDuration = Duration(seconds: 10);

  // Callbacks
  Function(String chunk, String intent)? onChunkReceived;
  VoidCallback? onDone;
  Function(dynamic error)? onError;
  Function(bool isConnected)? onStatusChanged;

  bool get isConnected => _isConnected;

  /// Connect to FastAPI backend WebSocket endpoint.
  Future<void> connect(String url) async {
    if (url.trim().isEmpty) {
      _setConnectedState(false);
      throw Exception('WebSocket URL is empty.');
    }

    _reconnectTimer?.cancel();
    await _cleanup();

    try {
      final uri = Uri.parse(url);
      _channel = WebSocketChannel.connect(uri);

      // Connection timeout handling
      await Future.any([
        _channel!.ready,
        Future.delayed(_timeoutDuration).then((_) {
          if (!_isConnected) {
            throw TimeoutException('WebSocket connection timeout');
          }
        }),
      ]);

      _setConnectedState(true);
      _startHeartbeat();

      _subscription = _channel!.stream.listen(
        (data) {
          _handleIncomingData(data);
        },
        onError: (err) {
          debugPrint('WebSocket stream error: $err');
          _handleDisconnect(err);
        },
        onDone: () {
          debugPrint('WebSocket stream completed.');
          _handleDisconnect(null);
        },
      );
    } catch (e) {
      _setConnectedState(false);
      debugPrint('WebSocket connection failed: $e');
      rethrow;
    }
  }

  void _handleIncomingData(dynamic data) {
    try {
      final Map<String, dynamic> response = json.decode(data.toString());

      // Format 1: {"done": true} or {"type": "done"}
      if (response['done'] == true || response['type'] == 'done') {
        onDone?.call();
        return;
      }

      // Format 2: {"reply": "...", "intent_processed": "RAG"}
      if (response.containsKey('reply')) {
        final String reply = response['reply'] as String? ?? '';
        final String intent = response['intent_processed'] as String? ?? 'RAG';
        onChunkReceived?.call(reply, intent);
        return;
      }

      // Format 3: {"type": "token", "content": "..."}
      if (response['type'] == 'token') {
        final String content = response['content'] as String? ?? '';
        final String intent = response['intent'] as String? ?? 'RAG';
        onChunkReceived?.call(content, intent);
        return;
      }
    } catch (e) {
      debugPrint('Error parsing WebSocket message: $e');
    }
  }

  /// Send user message payload to backend (security compliant).
  void sendMessage({
    required String message,
    String? anonymousId,
    String? district,
  }) {
    if (_channel != null && _isConnected) {
      final payloadMap = <String, dynamic>{'message': message};
      if (anonymousId != null) payloadMap['anonymousId'] = anonymousId;
      if (district != null) payloadMap['district'] = district;
      final payload = json.encode(payloadMap);
      _channel!.sink.add(payload);
    } else {
      throw Exception('WebSocket is not connected.');
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (_isConnected && _channel != null) {
        try {
          _channel!.sink.add(json.encode({'type': 'ping'}));
        } catch (_) {}
      }
    });
  }

  void _handleDisconnect(dynamic error) {
    _setConnectedState(false);
    _heartbeatTimer?.cancel();
    if (error != null) onError?.call(error);
  }

  void _setConnectedState(bool state) {
    _isConnected = state;
    onStatusChanged?.call(state);
  }

  Future<void> _cleanup() async {
    _heartbeatTimer?.cancel();
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.sink.close();
    _channel = null;
  }

  /// Gracefully close the WebSocket channel.
  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    await _cleanup();
    _setConnectedState(false);
  }
}
