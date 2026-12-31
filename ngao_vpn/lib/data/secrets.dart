import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Sign-in token, WireGuard keys and imported configuration, held in the
/// Android Keystore or the iOS Keychain.
abstract class Secrets {
  static const token = 'token';
  static const privateKey = 'wg_private';
  static const publicKey = 'wg_public';
  static const imported = 'wg_imported';

  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class DeviceSecrets implements Secrets {
  static const _store = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _store.read(key: key);
  @override
  Future<void> write(String key, String value) => _store.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _store.delete(key: key);
}

/// For demo mode and tests. Nothing is kept after the app closes.
class MemorySecrets implements Secrets {
  final _map = <String, String>{};
  @override
  Future<String?> read(String key) async => _map[key];
  @override
  Future<void> write(String key, String value) async => _map[key] = value;
  @override
  Future<void> delete(String key) async => _map.remove(key);
}
