/// Build-time settings, passed with --dart-define.
class AppConfig {
  /// Example: --dart-define=API_BASE_URL=https://api.example.com/v1
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// With no API address the app runs on made-up data and opens no tunnel.
  static const demo = apiBaseUrl == '';
}
