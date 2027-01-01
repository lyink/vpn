import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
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

class FirebasePush implements PushService {
  FirebaseMessaging get _m => FirebaseMessaging.instance;
  @override
  Future<void> register() => _m.register();
  @override
  Future<void> unregister() => _m.unregister();
  @override
  Stream<String> get tokens => _m.onRegistered;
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
      service.unregister().catchError((Object _) {});
      return;
    }
    _sub = service.tokens.listen((token) {
      _token = token;
      _save(token, lang);
    });
    final known = _token;
    if (known != null) _save(known, lang); // The language changed
    service.register().catchError((Object _) {});
  }

  Future<void> _save(String token, String lang) async {
    try {
      await ref.read(repositoryProvider).savePushToken(token, lang);
    } catch (_) {
      // Offline: the next start or token refresh sends it again.
    }
  }
}
