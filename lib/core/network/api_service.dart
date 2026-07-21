import 'dart:async';
import 'package:http/http.dart' as http;
import '../config/environment.dart';

/// REST API service wrapper for HTTP calls.
class ApiService {
  final http.Client _client = http.Client();

  Future<bool> checkBackendHealth([String? url]) async {
    final targetUrl = url ?? Environment.apiBaseUrl;
    if (targetUrl.trim().isEmpty) return false;

    try {
      final uri = Uri.parse('$targetUrl/health');
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 4));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _client.close();
  }
}
