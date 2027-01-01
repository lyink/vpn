import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/firebase.dart';
import 'settings.dart';

/// Push through Firebase, behind a small interface so tests can use a fake.
abstract class PushService {
  /// Gets (or refreshes) this phone's push token, which arrives on [tokens].
  Future<void> register();
  Future<void> unregister();
  Stream<String> get tokens;
}

/// Uses FCM registration tokens, which the backend sends to (FCM HTTP v1).
/// firebase_messaging 17's register()/onRegistered only work with installation
/// IDs turned on, which disables these tokens; getToken() still works.
class FirebasePush implements PushService {
  FirebaseMessaging get _m => FirebaseMessaging.instance;
  final _tokens = StreamController<String>.broadcast();
  StreamSubscription<String>? _refresh;

  @override
  Future<void> register() async {
    _refresh ??= _m.onTokenRefresh.listen(_tokens.add);
    final token = await _m.getToken();
    if (token != null) _tokens.add(token);
  }

  @override
  Future<void> unregister() async {
    await _refresh?.cancel();
    _refresh = null;
    await _m.deleteToken();
  }

  @override
  Stream<String> get tokens => _tokens.stream;
}

/// Null in the demo and wherever Firebase didn't start.
final pushServiceProvider = Provider<PushService?>((ref) => AppFirebase.ready ? FirebasePush() : null);

/// Keeps the backend told where to send this phone's notifications, and in
/// which language, while someone is signed in. Signing out deletes the token
/// on the backend with the session, and here with unregister().
final pushProvider = NotifierProvider<PushNotifier, void>(PushNotifier.new);

class PushNotifier extends Notifier<void> {
  StreamSubscription<String>? _sub;
  String? _token;

  @override
  void build() {
    final service = ref.watch(pushServiceProvider);
    final signedIn = ref.watch(accountProvider.select((a) => a != null));
    final lang = ref.watch(settingsProvider.select((s) => s.lang));
    ref.onDispose(() => _sub?.cancel());
    if (service == null) return;
    if (!signedIn) {
      _token = null;
      service.unregister().catchError((Object e) => _log('unregister', e));
      return;
    }
    _sub = service.tokens.listen((token) {
      _token = token;
      _save(token, lang);
    });
    final known = _token;
    if (known != null) _save(known, lang); // The language changed
    service.register().catchError((Object e) => _log('register', e));
  }

  /// Debug builds only, and never the token.
  static void _log(String what, Object e) {
    if (kDebugMode) debugPrint('Push $what failed: ${e.runtimeType} $e');
  }

  Future<void> _save(String token, String lang) async {
    try {
      await ref.read(repositoryProvider).savePushToken(token, lang);
    } catch (e) {
      // Offline: the next start or token refresh sends it again.
      _log('save', e);
    }
  }
}
