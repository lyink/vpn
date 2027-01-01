import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/config.dart';

/// Google refused or failed, other than the person closing the picker.
class GoogleAuthError implements Exception {
  const GoogleAuthError(this.code);
  final String code;
}

/// Gets a Google ID token for the backend, behind an interface for tests.
abstract class GoogleAuth {
  /// Null when the person closes the account picker.
  Future<String?> idToken();
  Future<void> signOut();
}

class PluginGoogleAuth implements GoogleAuth {
  bool _ready = false;
  GoogleSignIn get _g => GoogleSignIn.instance;

  Future<void> _init() async {
    if (_ready) return;
    // The web client ID makes Google put the backend's audience in the token.
    await _g.initialize(serverClientId: AppConfig.googleWebClientId);
    _ready = true;
  }

  @override
  Future<String?> idToken() async {
    try {
      await _init();
      final account = await _g.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw const GoogleAuthError('no_token');
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw GoogleAuthError(e.code.name);
    }
  }

  @override
  Future<void> signOut() async {
    if (!_ready) return;
    try {
      await _g.signOut();
    } catch (_) {
      // Nothing to do: the next sign-in shows the picker anyway.
    }
  }
}

final googleAuthProvider = Provider<GoogleAuth>((ref) => PluginGoogleAuth());
