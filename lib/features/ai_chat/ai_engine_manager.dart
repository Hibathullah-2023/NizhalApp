import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/config/environment.dart';
import '../../core/network/connection_monitor.dart';
import '../../core/network/websocket_service.dart';
import 'domain/entities/chat_message_entity.dart';

enum ConnectionStateMode { connectedRAG, usingOfflineGemini, reconnecting }

/// AIEngineManager — Core Dual-Engine Orchestrator.
/// Manages WebSocket connection to FastAPI RAG backend with auto-failover to Gemini
/// and seamless background reconnection.
class AIEngineManager {
  final WebSocketService _webSocketService;
  final ConnectionMonitor _connectionMonitor;

  AIEngineMode _activeMode = AIEngineMode.gemini;
  ConnectionStateMode _statusMode = ConnectionStateMode.usingOfflineGemini;

  Timer? _retryTimer;
  bool _isConnecting = false;
  int _reconnectAttempts = 0;

  final _modeController = StreamController<AIEngineMode>.broadcast();
  final _statusController = StreamController<ConnectionStateMode>.broadcast();
  final _eventController = StreamController<String>.broadcast();

  AIEngineManager({
    required WebSocketService webSocketService,
    required ConnectionMonitor connectionMonitor,
  }) : _webSocketService = webSocketService,
       _connectionMonitor = connectionMonitor {
    _initListeners();
  }

  AIEngineMode get activeMode => _activeMode;
  ConnectionStateMode get statusMode => _statusMode;
  Stream<AIEngineMode> get modeStream => _modeController.stream;
  Stream<ConnectionStateMode> get statusStream => _statusController.stream;
  Stream<String> get eventStream => _eventController.stream;

  void _initListeners() {
    _webSocketService.onStatusChanged = (isConnected) {
      if (isConnected) {
        _setMode(AIEngineMode.rag, ConnectionStateMode.connectedRAG);
        _reconnectAttempts = 0;
        _stopBackgroundRetry();
      } else {
        _handleDisconnect();
      }
    };

    _connectionMonitor.statusStream.listen((netStatus) {
      if (netStatus == ConnectionStateStatus.connected &&
          _activeMode == AIEngineMode.gemini) {
        attemptBackendConnection();
      }
    });
  }

  String get targetWsUrl {
    if (Environment.websocketUrl.isNotEmpty) {
      return Environment.websocketUrl;
    }
    // Default development fallback
    return kIsWeb ? 'ws://localhost:8000/chat' : 'ws://10.0.2.2:8000/chat';
  }

  /// Initial attempt to connect to FastAPI WebSocket
  Future<void> initialize() async {
    await attemptBackendConnection();
  }

  Future<void> attemptBackendConnection({
    bool isBackgroundRetry = false,
  }) async {
    if (_isConnecting) return;
    _isConnecting = true;

    _statusController.add(ConnectionStateMode.reconnecting);

    try {
      await _webSocketService.connect(targetWsUrl);
      _setMode(AIEngineMode.rag, ConnectionStateMode.connectedRAG);
      _eventController.add(
        isBackgroundRetry
            ? 'Reconnected to RAG Model'
            : 'Connected to RAG Model',
      );
    } catch (e) {
      debugPrint(
        'FastAPI WebSocket backend unreachable: $e. Fallback to Gemini.',
      );
      _setMode(AIEngineMode.gemini, ConnectionStateMode.usingOfflineGemini);
      _eventController.add(
        isBackgroundRetry
            ? 'RAG Reconnection Failed. Current Model: Gemini'
            : 'RAG Connection Failed. Connected to Gemini Model',
      );
      _startBackgroundRetry();
    } finally {
      _isConnecting = false;
    }
  }

  void _handleDisconnect() {
    _setMode(AIEngineMode.gemini, ConnectionStateMode.usingOfflineGemini);
    _eventController.add('Disconnected from RAG. Current Model: Gemini');
    _startBackgroundRetry();
  }

  void _startBackgroundRetry() {
    if (_retryTimer?.isActive == true) return;

    // Retry RAG backend connection every 5 minutes
    _retryTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      if (!_webSocketService.isConnected && !_isConnecting) {
        _reconnectAttempts++;
        debugPrint(
          '5-minute periodic RAG retry attempt #$_reconnectAttempts...',
        );
        await attemptBackendConnection(isBackgroundRetry: true);
      }
    });
  }

  void _stopBackgroundRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _setMode(AIEngineMode mode, ConnectionStateMode status) {
    _activeMode = mode;
    _statusMode = status;
    _modeController.add(mode);
    _statusController.add(status);
  }

  void dispose() {
    _stopBackgroundRetry();
    _modeController.close();
    _statusController.close();
    _eventController.close();
  }
}
