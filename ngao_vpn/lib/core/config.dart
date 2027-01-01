/// Build-time settings, passed with --dart-define.
class AppConfig {
  /// Example: --dart-define=API_BASE_URL=https://api.example.com/v1
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// With no API address the app runs on made-up data and opens no tunnel.
  static const demo = apiBaseUrl == '';

  /// Google sign-in: the OAuth web client ID of the Firebase project.
  /// Example: --dart-define=GOOGLE_WEB_CLIENT_ID=1234-abc.apps.googleusercontent.com
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Live builds show "Continue with Google" only when they have a client ID.
  static const googleSignIn = !demo && googleWebClientId != '';
}
