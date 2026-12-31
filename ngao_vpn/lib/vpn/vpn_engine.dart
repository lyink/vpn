import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';

/// What the tunnel itself is doing. On Android this comes from
/// TunnelController.kt, which keeps running when the app is closed.
enum TunnelState { down, connecting, up, reconnecting }

@immutable
class TunnelStatus {
  const TunnelStatus({
    required this.state,
    this.rx = 0,
    this.tx = 0,
    this.since,
    this.handshake,
    this.attempts = 0,
    this.serverId,
    this.label = '',
    this.reason,
    this.detail,
    this.selfExcluded = false,
    this.lockdown = false,
    this.network = true,
    this.address,
  });

  static const down = TunnelStatus(state: TunnelState.down);

  final TunnelState state;

  /// Bytes received and sent since the tunnel was asked for.
  final int rx, tx;
  final DateTime? since, handshake;

  /// Tries to bring a lost link back since it last worked.
  final int attempts;
  final String? serverId;
  final String label;

  /// Why it is down or retrying: revoked, stopped, config, permission, start, dns or other.
  final String? reason;

  /// Where a bad configuration is wrong, such as "peer:endpoint".
  final String? detail;

  /// True when this app's own calls go around the tunnel.
  final bool selfExcluded;

  /// Android's "Block connections without VPN" is on.
  final bool lockdown;

  /// False while the phone has no network at all.
  final bool network;

  /// The tunnel's own address, such as 10.8.0.14.
  final String? address;

  bool get open => state != TunnelState.down;

  factory TunnelStatus.fromMap(Map<String, dynamic> m) {
    DateTime? time(Object? v) => v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    return TunnelStatus(
      state: TunnelState.values.firstWhere((s) => s.name == m['state'], orElse: () => TunnelState.down),
      rx: (m['rx'] as num? ?? 0).toInt(),
      tx: (m['tx'] as num? ?? 0).toInt(),
      since: time(m['since']),
      handshake: time(m['handshake']),
      attempts: (m['attempts'] as num? ?? 0).toInt(),
      serverId: m['server_id'] as String?,
      label: m['label'] as String? ?? '',
      reason: m['reason'] as String?,
      detail: m['detail'] as String?,
      selfExcluded: m['self_excluded'] as bool? ?? false,
      lockdown: m['lockdown'] as bool? ?? false,
      network: m['network'] as bool? ?? true,
      address: m['address'] as String?,
    );
  }
}

/// Opens and closes the tunnel on this device.
abstract class VpnEngine {
  /// Shows the system's VPN question if needed. False when the person says no.
  Future<bool> requestPermission();

  /// Android 13 and later hide the VPN notification until this is allowed.
  Future<void> requestNotifications();
  Future<({String privateKey, String publicKey})> newKeys();

  /// Opens the tunnel and keeps it open, also with the app closed, until [down].
  /// [label] and [lang] are for the notification.
  Future<void> up(String wgQuickConfig, {String? serverId, String label = '', String lang = 'en'});
  Future<void> down();
  Future<TunnelStatus> status();

  /// Null when the WireGuard library accepts [wgQuickConfig], otherwise where
  /// it is wrong, such as "peer:endpoint".
  Future<String?> validate(String wgQuickConfig);
  Future<List<InstalledApp>> apps();
  Future<void> openSystemVpnSettings();
}

/// The real thing on Android, through MainActivity.kt, TunnelController.kt and
/// the WireGuard library. iOS needs a Network Extension, which isn't written:
/// calls there throw MissingPluginException, and the app says connecting isn't supported.
class WireGuardEngine implements VpnEngine {
  static const _channel = MethodChannel('tz.co.ngaovpn/tunnel');

  @override
  Future<bool> requestPermission() async => await _channel.invokeMethod<bool>('requestPermission') ?? false;

  @override
  Future<void> requestNotifications() => _channel.invokeMethod<void>('requestNotifications');

  @override
  Future<({String privateKey, String publicKey})> newKeys() async {
    final m = (await _channel.invokeMapMethod<String, String>('newKeys'))!;
    return (privateKey: m['private']!, publicKey: m['public']!);
  }

  @override
  Future<void> up(String wgQuickConfig, {String? serverId, String label = '', String lang = 'en'}) =>
      _channel.invokeMethod<void>(
          'up', {'config': wgQuickConfig, 'server_id': serverId, 'label': label, 'lang': lang});

  @override
  Future<void> down() => _channel.invokeMethod<void>('down');

  @override
  Future<TunnelStatus> status() async {
    final m = await _channel.invokeMapMethod<String, dynamic>('status');
    return m == null ? TunnelStatus.down : TunnelStatus.fromMap(m);
  }

  @override
  Future<String?> validate(String wgQuickConfig) => _channel.invokeMethod<String>('validate', wgQuickConfig);

  @override
  Future<List<InstalledApp>> apps() async {
    final list = await _channel.invokeListMethod<Map<dynamic, dynamic>>('apps') ?? const [];
    return [for (final a in list) InstalledApp(a['id'] as String, a['name'] as String)];
  }

  @override
  Future<void> openSystemVpnSettings() => _channel.invokeMethod<void>('vpnSettings');
}

/// Pretends to connect. No tunnel is opened and no traffic is protected.
class DemoEngine implements VpnEngine {
  final _random = Random();
  bool _up = false;
  int _rx = 0, _tx = 0;
  DateTime? _since;
  String? _serverId;
  String _label = '';

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> requestNotifications() async {}

  @override
  Future<({String privateKey, String publicKey})> newKeys() async => (privateKey: 'DEMO', publicKey: 'DEMO');

  @override
  Future<void> up(String wgQuickConfig, {String? serverId, String label = '', String lang = 'en'}) async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _rx = _tx = 0;
    _up = true;
    _since = DateTime.now();
    _serverId = serverId;
    _label = label;
  }

  @override
  Future<void> down() async {
    _up = false;
    _since = null;
  }

  @override
  Future<TunnelStatus> status() async {
    if (!_up) return TunnelStatus.down;
    _rx += 4200000 + _random.nextInt(2200000);
    _tx += 1100000 + _random.nextInt(700000);
    return TunnelStatus(
        state: TunnelState.up, rx: _rx, tx: _tx, since: _since, serverId: _serverId, label: _label, selfExcluded: true);
  }

  @override
  Future<String?> validate(String wgQuickConfig) async => looksLikeWireGuard(wgQuickConfig) ? null : 'config:unknown';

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
