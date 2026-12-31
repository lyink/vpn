import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';

@immutable
class TunnelStats {
  const TunnelStats({required this.up, this.rx = 0, this.tx = 0});
  final bool up;

  /// Bytes received and sent since the tunnel opened.
  final int rx, tx;
}

/// Opens and closes the tunnel on this device.
abstract class VpnEngine {
  /// Shows the system's VPN question if needed. False when the person says no.
  Future<bool> requestPermission();
  Future<({String privateKey, String publicKey})> newKeys();
  Future<void> up(String wgQuickConfig);
  Future<void> down();
  Future<TunnelStats> stats();
  Future<List<InstalledApp>> apps();
  Future<void> openSystemVpnSettings();
}

/// The real thing on Android, through MainActivity.kt and the WireGuard library.
/// iOS needs a Network Extension, which isn't written: calls there throw
/// MissingPluginException, and the app says connecting isn't supported.
class WireGuardEngine implements VpnEngine {
  static const _channel = MethodChannel('tz.co.ngaovpn/tunnel');

  @override
  Future<bool> requestPermission() async => await _channel.invokeMethod<bool>('requestPermission') ?? false;

  @override
  Future<({String privateKey, String publicKey})> newKeys() async {
    final m = (await _channel.invokeMapMethod<String, String>('newKeys'))!;
    return (privateKey: m['private']!, publicKey: m['public']!);
  }

  @override
  Future<void> up(String wgQuickConfig) => _channel.invokeMethod<void>('up', wgQuickConfig);

  @override
  Future<void> down() => _channel.invokeMethod<void>('down');

  @override
  Future<TunnelStats> stats() async {
    final m = (await _channel.invokeMapMethod<String, dynamic>('stats'))!;
    return TunnelStats(up: m['up'] as bool, rx: (m['rx'] as num).toInt(), tx: (m['tx'] as num).toInt());
  }

  @override
  Future<List<InstalledApp>> apps() async {
    final list = await _channel.invokeListMethod<Map<dynamic, dynamic>>('apps') ?? const [];
    return [for (final a in list) InstalledApp(a['id'] as String, a['name'] as String)];
  }

  @override
  Future<void> openSystemVpnSettings() => _channel.invokeMethod<void>('vpnSettings');
}

/// Pretends to connect. No traffic is protected.
class DemoEngine implements VpnEngine {
  final _random = Random();
  bool _up = false;
  int _rx = 0, _tx = 0;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<({String privateKey, String publicKey})> newKeys() async => (privateKey: 'DEMO', publicKey: 'DEMO');

  @override
  Future<void> up(String wgQuickConfig) async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _rx = _tx = 0;
    _up = true;
  }

  @override
  Future<void> down() async => _up = false;

  @override
  Future<TunnelStats> stats() async {
    if (_up) {
      _rx += 4200000 + _random.nextInt(2200000);
      _tx += 1100000 + _random.nextInt(700000);
    }
    return TunnelStats(up: _up, rx: _rx, tx: _tx);
  }

  @override
  Future<List<InstalledApp>> apps() async => const [
        InstalledApp('demo.browser', 'Browser'),
        InstalledApp('demo.messages', 'Messages'),
        InstalledApp('demo.money', 'Mobile money'),
        InstalledApp('demo.bank', 'Banking'),
        InstalledApp('demo.email', 'Email'),
        InstalledApp('demo.video', 'Video'),
      ];

  @override
  Future<void> openSystemVpnSettings() async {}
}
