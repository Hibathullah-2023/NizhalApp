/// Environment configuration wrapper using Flutter compile-time --dart-define flags.
/// Guarantees no hardcoded URLs or exposed credentials anywhere in source code.
class Environment {
  /// WebSocket endpoint for FastAPI RAG backend.
  /// Example: --dart-define=WS_URL=wss://api.nizhal.kerala.gov.in/chat
  static const String websocketUrl = String.fromEnvironment(
    'WS_URL',
    defaultValue: '',
  );

  /// REST API Base URL for backend.
  /// Example: --dart-define=API_URL=https://api.nizhal.kerala.gov.in
  static const String apiBaseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: '',
  );

  /// Gemini API Key for Fallback Mode.
  /// Example: --dart-define=GEMINI_API_KEY=AIzaSy...
  static const String geminiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );
}
