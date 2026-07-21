import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';

enum ConnectionStateStatus { connected, disconnected, reconnecting }

/// Monitored network status provider.
class ConnectionMonitor {
  final Connectivity _connectivity = Connectivity();
  final _controller = StreamController<ConnectionStateStatus>.broadcast();

  ConnectionMonitor() {
    _connectivity.onConnectivityChanged.listen((results) {
      final hasConnection = results.any((r) => r != ConnectivityResult.none);
      _controller.add(
        hasConnection
            ? ConnectionStateStatus.connected
            : ConnectionStateStatus.disconnected,
      );
    });
  }

  Stream<ConnectionStateStatus> get statusStream => _controller.stream;

  Future<bool> checkInternet() async {
    final results = await _connectivity.checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  void dispose() {
    _controller.close();
  }
}
