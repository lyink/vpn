import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/secrets.dart';
import '../vpn/vpn_engine.dart';
import 'data.dart';
import 'settings.dart';

enum VpnPhase { disconnected, connecting, connected, reconnecting, offline }

enum VpnError {
  permission,
  noReply,
  stopped,

  /// Another VPN app took over, or the VPN permission was removed.
  revoked,
  config,
  unsupported,

  /// The backend said no. VpnState.detail holds its words.
  refused,

  /// The server dropped this phone because Premium ended.
  premiumEnded,

  /// The server dropped this phone because today's free data is used up.
  limitReached,
  other,
}

/// What the backend says about this person using a server right now.
enum Access { allowed, premiumEnded, limitReached, unreachable }

@immutable
class Speed {
  const Speed(this.down, this.up);

  /// Megabits per second.
  final double down, up;
}

@immutable
class VpnState {
  const VpnState({
    this.phase = VpnPhase.disconnected,
    this.error,
    this.detail,
    this.configAt,
    this.upgrade = false,
    this.waitingForNetwork = false,
    this.server,
    this.address,
    this.since,
    this.rx = 0,
    this.tx = 0,
    this.speed = const Speed(0, 0),
    this.seconds = const [],
    this.minutes = const [],
  });

  final VpnPhase phase;
  final VpnError? error;

  /// The backend's own explanation, shown instead of a general message.
  final String? detail;

  /// Where a configuration is wrong, such as "peer:endpoint".
  final String? configAt;

  /// Premium would fix the error, so Home offers Upgrade.
  final bool upgrade;

  /// Reconnecting, but the phone has no network at all.
  final bool waitingForNetwork;

  /// The server in use. Null for an imported configuration.
  final VpnServer? server;
  final String? address;
  final DateTime? since;
  final int rx, tx;
  final Speed speed;

  /// One entry a second for the last minute, and one a minute for the last day.
  final List<Speed> seconds, minutes;

  bool get isOn => phase == VpnPhase.connected || phase == VpnPhase.reconnecting;
  Duration get elapsed => since == null ? Duration.zero : DateTime.now().difference(since!);

  VpnState copyWith({
    VpnPhase? phase,
    VpnServer? server,
    bool? waitingForNetwork,
    int? rx,
    int? tx,
    Speed? speed,
    List<Speed>? seconds,
    List<Speed>? minutes,
  }) =>
      VpnState(
        phase: phase ?? this.phase,
        waitingForNetwork: waitingForNetwork ?? this.waitingForNetwork,
        server: server ?? this.server,
        address: address,
        since: since,
        rx: rx ?? this.rx,
        tx: tx ?? this.tx,
        speed: speed ?? this.speed,
        seconds: seconds ?? this.seconds,
        minutes: minutes ?? this.minutes,
      );
}

final vpnProvider = NotifierProvider<VpnNotifier, VpnState>(VpnNotifier.new);

class VpnNotifier extends Notifier<VpnState> {
  /// How long a server has to answer the first handshake.
  static const _handshake = Duration(seconds: 15);

  /// How long an access check may take.
  static const _checkTimeout = Duration(seconds: 8);

  /// Least time between two access checks, and between two fetches of
  /// today's data while connected.
  static const _every = Duration(minutes: 1);

  /// Failed tries on one server before moving to another, with Automatic server on.
  static const switchAfter = 3;

  /// Goes up with every connect or disconnect, so that a slow, cancelled
  /// attempt can tell it is no longer wanted.
  int _run = 0;
  Timer? _ticker;
  bool _reading = false;
  DateTime _lastTick = DateTime.now();
  final _minute = <Speed>[];
  String? _lastConfig;
  bool _checking = false;
  DateTime? _checkedAt;
  DateTime _usageAt = DateTime.now();

  /// Servers given up on since the person last tapped Connect.
  final _tried = <String>{};

  /// Tunnel calls run one after another, in the order they were asked for.
  Future<void> _queue = Future<void>.value();

  /// The configuration last used, for export. It holds the private key.
  String? get lastConfig => _lastConfig;

  VpnEngine get _engine => ref.read(engineProvider);
  DateTime _now() => ref.read(clockProvider)();

  @override
  VpnState build() {
    ref.onDispose(() => _ticker?.cancel());
    Future.microtask(_restore);
    return const VpnState();
  }

  Future<T> _serial<T>(Future<T> Function() work) {
    final next = _queue.then((_) => work());
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// The app was closed with the tunnel open, or Android opened it for
  /// always-on: show it as it is.
  Future<void> _restore() async {
    final run = _run;
    TunnelStatus st;
    try {
      st = await _serial(_engine.status);
    } catch (_) {
      return; // No tunnel on this device
    }
    if (!ref.mounted || run != _run) return; // Someone tapped first
    if (!st.open) {
      final error = _reasonError(st.reason);
      if (error != null) state = VpnState(error: error, configAt: st.detail);
      return;
    }
    _run++;
    final now = _now();
    state = VpnState(
      phase: st.state == TunnelState.reconnecting ? VpnPhase.reconnecting : VpnPhase.connected,
      server: _serverFor(st.serverId),
      address: st.address,
      since: st.since ?? now,
      rx: st.rx,
      tx: st.tx,
      waitingForNetwork: !st.network,
    );
    _startTicker(now);
    if (st.serverId != null && state.server == null) {
      // The list is still loading. Fill the server in when it arrives.
      final restored = _run;
      try {
        await ref.read(serversProvider.future);
      } catch (_) {
        return;
      }
      final server = _serverFor(st.serverId);
      if (ref.mounted && restored == _run && server != null) state = state.copyWith(server: server);
    }
  }

  VpnServer? _serverFor(String? id) {
    if (id == null) return null;
    for (final s in ref.read(serversProvider).value ?? const <VpnServer>[]) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> toggle() async {
    switch (state.phase) {
      case VpnPhase.disconnected || VpnPhase.offline:
        await connect();
      case VpnPhase.connecting || VpnPhase.connected || VpnPhase.reconnecting:
        await disconnect();
    }
  }

  /// Connects to [to], or to the server Connect would pick.
  Future<void> connect({VpnServer? to}) async {
    final run = ++_run;
    bool cancelled() => !ref.mounted || run != _run;
    final settings = ref.read(settingsProvider);
    final server = settings.useImported ? null : to ?? ref.read(currentServerProvider);
    if (to == null) _tried.clear();
    final history = state.minutes;
    state = VpnState(phase: VpnPhase.connecting, server: server, minutes: history);
    _log('connecting');
    try {
      if (!await _engine.requestPermission()) throw VpnError.permission;
      if (cancelled()) return;
      unawaited(_engine.requestNotifications().catchError((Object _) {}));
      final config = settings.useImported ? await _importedConfig() : await _serverConfig(server, settings);
      if (cancelled()) return;
      final label = server == null ? 'NgaoVPN' : '${server.name(settings.lang == 'sw')} · ${server.city}';
      await _serial(() => _engine.up(config, serverId: server?.id, label: label, lang: settings.lang));
      _lastConfig = config;
      if (cancelled()) {
        // A later tap wins. Close this tunnel unless a newer one owns it.
        if (ref.mounted && state.phase == VpnPhase.disconnected) await _closeQuietly();
        return;
      }
      final st = await _waitForReply(cancelled);
      if (cancelled()) return;
      final now = _now();
      state = VpnState(
          phase: VpnPhase.connected,
          server: server,
          address: addressIn(config),
          since: st.since ?? now,
          rx: st.rx,
          tx: st.tx,
          minutes: history);
      _startTicker(now);
      _log('connected');
      HapticFeedback.mediumImpact();
    } catch (e) {
      if (cancelled()) return;
      final failed = ++_run;
      await _closeQuietly();
      if (!ref.mounted || failed != _run) return;
      final offline = isOffline(e);
      final refused = e is ApiException ? e : null;
      // A 403 may be Premium or today's limit. Asking tells which.
      var upgrade = false;
      if (refused?.status == 403 && server != null) {
        // Staff may have made this server Premium after the list loaded, so
        // look at the list as it is now before deciding what caused the 403.
        var current = server;
        ref.invalidate(serversProvider);
        try {
          final fresh = await ref.read(serversProvider.future).timeout(_checkTimeout);
          current = fresh.firstWhere((s) => s.id == server.id, orElse: () => server);
        } catch (_) {
          // Keep what we had.
        }
        if (!ref.mounted || failed != _run) return;
        final access = await _access(current);
        if (!ref.mounted || failed != _run) return;
        upgrade = access == Access.premiumEnded || access == Access.limitReached;
      }
      if (refused?.status == 404) ref.invalidate(serversProvider); // That server has gone
      state = VpnState(
        phase: offline ? VpnPhase.offline : VpnPhase.disconnected,
        error: offline ? null : _errorFrom(e),
        detail: refused?.message,
        configAt: e is PlatformException && e.code == 'config' ? e.message : null,
        upgrade: upgrade,
        server: server,
        minutes: history,
      );
      _log('failed');
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> disconnect({VpnError? error, bool upgrade = false}) async {
    _run++;
    _ticker?.cancel();
    if (state.isOn || state.phase == VpnPhase.connecting) _log('disconnected');
    ref.read(usageProvider.notifier).save();
    state = VpnState(error: error, upgrade: upgrade, server: state.server, minutes: state.minutes);
    await _closeQuietly();
  }

  /// After a different server is picked: move over if a tunnel is open.
  Future<void> reconnectIfOn() async {
    if (state.phase == VpnPhase.disconnected || state.phase == VpnPhase.offline) return;
    await connect();
  }

  Future<void> _closeQuietly() async {
    try {
      await _serial(_engine.down);
    } catch (_) {
      // Nothing was open, or this device can't open one.
    }
  }

  static VpnError? _reasonError(String? reason) => switch (reason) {
        null => null,
        'revoked' => VpnError.revoked,
        'stopped' => VpnError.stopped,
        'config' => VpnError.config,
        'permission' => VpnError.permission,
        _ => VpnError.other,
      };

  static VpnError _errorFrom(Object e) {
    if (e is VpnError) return e;
    if (e is ApiException) return VpnError.refused;
    if (e is MissingPluginException) return VpnError.unsupported;
    if (e is PlatformException && e.code == 'config') return VpnError.config;
    return VpnError.other;
  }

  Future<String> _importedConfig() async {
    final text = await ref.read(secretsProvider).read(Secrets.imported);
    if (text == null) throw VpnError.config;
    return text;
  }

  Future<String> _serverConfig(VpnServer? server, AppSettings settings) async {
    if (server == null) {
      // The list never loaded. Asking again tells a lost network from a fault,
      // and gets the list ready for the next tap.
      await ref.read(repositoryProvider).servers();
      ref.invalidate(serversProvider);
      throw VpnError.other;
    }
    final secrets = ref.read(secretsProvider);
    var private = await secrets.read(Secrets.privateKey);
    var public = await secrets.read(Secrets.publicKey);
    if (private == null || public == null) {
      final keys = await _engine.newKeys();
      private = keys.privateKey;
      public = keys.publicKey;
      await secrets.write(Secrets.privateKey, private);
      await secrets.write(Secrets.publicKey, public);
    }
    final config = await ref.read(repositoryProvider).tunnelConfig(server.id, public);
    return config.toWgQuick(privateKey: private, customDns: settings.customDns, directApps: settings.directApps);
  }

  /// An open tunnel only means the phone is ready. Bytes coming back prove
  /// that the server is there, so wait for them before saying Connected.
  Future<TunnelStatus> _waitForReply(bool Function() cancelled) async {
    const every = Duration(milliseconds: 400);
    for (var i = 0; i * every.inMilliseconds < _handshake.inMilliseconds; i++) {
      if (cancelled()) return TunnelStatus.down;
      final st = await _serial(_engine.status);
      if (!st.open) throw _reasonError(st.reason) ?? VpnError.noReply;
      if (st.state == TunnelState.up || st.rx > 0) return st;
      await Future<void>.delayed(every);
    }
    throw VpnError.noReply;
  }

  void _startTicker(DateTime now) {
    _lastTick = _usageAt = now;
    _checking = false;
    _checkedAt = null;
    _minute.clear();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_reading) return;
    _reading = true;
    final run = _run;
    try {
      final st = await _serial(_engine.status);
      if (!ref.mounted || run != _run) return;
      if (!st.open) {
        // Closed from outside: another VPN app, the system, or Disconnect in the notification.
        await disconnect(error: _reasonError(st.reason));
        return;
      }
      final now = _now();
      final secs = now.difference(_lastTick).inMilliseconds / 1000;
      _lastTick = now;
      final got = (st.rx - state.rx).clamp(0, 1 << 50).toInt();
      final sent = (st.tx - state.tx).clamp(0, 1 << 50).toInt();
      // The first reading includes the handshake, so it isn't a speed.
      final first = state.rx == 0 && state.tx == 0;
      final speed =
          first || secs <= 0 ? const Speed(0, 0) : Speed(got * 8 / 1e6 / secs, sent * 8 / 1e6 / secs);
      final phase = st.state == TunnelState.reconnecting ? VpnPhase.reconnecting : VpnPhase.connected;
      if (phase != state.phase) _log(phase == VpnPhase.reconnecting ? 'reconnecting' : 'connected');
      if (phase == VpnPhase.reconnecting) {
        _onStall(run, now);
        _maybeSwitch(st);
      } else {
        _checkedAt = null;
        if (now.difference(_usageAt) >= _every) {
          _usageAt = now;
          _watchLimit(run);
        }
      }

      _minute.add(speed);
      var minutes = state.minutes;
      if (_minute.length >= 60) {
        minutes = _last([...minutes, average(_minute)], 24 * 60);
        _minute.clear();
      }
      ref.read(usageProvider.notifier).add(got + sent);
      state = state.copyWith(
        phase: phase,
        waitingForNetwork: !st.network,
        rx: st.rx,
        tx: st.tx,
        speed: speed,
        seconds: _last([...state.seconds, speed], 60),
        minutes: minutes,
      );
    } on PlatformException {
      // One failed reading is not a lost connection.
    } finally {
      _reading = false;
    }
  }

  /// Asks the backend whether this person may still use [server]. Updates
  /// the account and today's data on the way. A 401 ends the session.
  Future<Access> _access(VpnServer server) async {
    final api = ref.read(repositoryProvider);
    try {
      final (account, usage) = await (api.me(), api.usage()).wait.timeout(_checkTimeout);
      if (!ref.mounted) return Access.unreachable;
      if (api is! DemoRepository && ref.read(accountProvider) != null) {
        ref.read(accountProvider.notifier).set(account);
      }
      ref.read(dataUsageProvider.notifier).put(usage);
      if (server.premium && !account.premium) return Access.premiumEnded;
      if (!account.premium && usage.reached) return Access.limitReached;
      return Access.allowed;
    } catch (_) {
      return Access.unreachable;
    }
  }

  /// While connected, at most once a minute: if today's free data is used
  /// up, the server is about to drop this phone, so say why now.
  Future<void> _watchLimit(int run) async {
    try {
      final usage = await ref.read(dataUsageProvider.notifier).fetch().timeout(_checkTimeout);
      final premium = ref.read(accountProvider)?.premium ?? false;
      if (ref.mounted && run == _run && !premium && usage.reached && state.server != null) {
        await disconnect(error: VpnError.limitReached, upgrade: true);
      }
    } catch (_) {
      // Next minute, then.
    }
  }

  /// The link has stalled. If access has ended, the server dropped this
  /// phone and waiting is pointless: disconnect and say why. This app's own
  /// calls go around the tunnel, also in lockdown, so the check gets through.
  void _onStall(int run, DateTime now) {
    final server = state.server;
    if (server == null || _checking) return; // An imported configuration isn't ours to check
    final last = _checkedAt;
    if (last != null && now.difference(last) < _every) return;
    _checkedAt = now;
    _checking = true;
    _access(server).then((access) async {
      _checking = false;
      if (!ref.mounted || run != _run) return;
      if (access == Access.premiumEnded || access == Access.limitReached) {
        await disconnect(
            error: access == Access.premiumEnded ? VpnError.premiumEnded : VpnError.limitReached, upgrade: true);
      }
    });
  }

  /// The tunnel has failed several times in a row. With Automatic server on,
  /// move to the fastest other allowed server not yet tried.
  void _maybeSwitch(TunnelStatus st) {
    final settings = ref.read(settingsProvider);
    final current = state.server;
    if (st.attempts < switchAfter || !settings.autoServer || settings.useImported || current == null) return;
    if (_checking) return; // Access first: switching won't help if it has ended
    final premium = ref.read(accountProvider)?.premium ?? false;
    _tried.add(current.id);
    final others = [
      for (final s in ref.read(serversProvider).value ?? const <VpnServer>[])
        if (!_tried.contains(s.id) && (premium || !s.premium)) s,
    ]..sort((a, b) => (a.ms ?? 1 << 30).compareTo(b.ms ?? 1 << 30));
    if (others.isEmpty) return; // Keep trying this one
    _log('switching');
    connect(to: others.first);
  }

  void _log(String event) => ref.read(logProvider.notifier).add(event, state.server?.city ?? '');

  static List<Speed> _last(List<Speed> list, int n) => list.length <= n ? list : list.sublist(list.length - n);

  static Speed average(List<Speed> list) => list.isEmpty
      ? const Speed(0, 0)
      : Speed(list.fold(0.0, (a, s) => a + s.down) / list.length, list.fold(0.0, (a, s) => a + s.up) / list.length);
}

/// Bytes used per day, such as {'2026-12-30': 1234}. Kept for two months.
final usageProvider = NotifierProvider<UsageNotifier, Map<String, int>>(UsageNotifier.new);

class UsageNotifier extends Notifier<Map<String, int>> {
  int _unsaved = 0;

  static String key(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

  @override
  Map<String, int> build() {
    final out = <String, int>{};
    for (final line in ref.watch(prefsProvider).getStringList('usage') ?? const <String>[]) {
      final parts = line.split('=');
      if (parts.length == 2) out[parts[0]] = int.tryParse(parts[1]) ?? 0;
    }
    return out;
  }

  void add(int bytes) {
    if (bytes <= 0) return;
    final today = key(DateTime.now());
    state = {...state, today: (state[today] ?? 0) + bytes};
    if (++_unsaved >= 15) save();
  }

  void save() {
    _unsaved = 0;
    final days = state.keys.toList()..sort();
    final keep = days.length > 62 ? days.sublist(days.length - 62) : days;
    ref.read(prefsProvider).setStringList('usage', [for (final d in keep) '$d=${state[d]}']);
  }

  static int today(Map<String, int> usage) => usage[key(DateTime.now())] ?? 0;
  static int month(Map<String, int> usage) {
    final prefix = key(DateTime.now()).substring(0, 7);
    return usage.entries.where((e) => e.key.startsWith(prefix)).fold(0, (a, e) => a + e.value);
  }
}

/// The last 100 connection events. In memory only, and never any sites.
final logProvider = NotifierProvider<LogNotifier, List<LogEntry>>(LogNotifier.new);

class LogNotifier extends Notifier<List<LogEntry>> {
  @override
  List<LogEntry> build() => const [];
  void add(String event, String server) => state = [LogEntry(DateTime.now(), event, server), ...state.take(99)];
  void clear() => state = const [];
}
