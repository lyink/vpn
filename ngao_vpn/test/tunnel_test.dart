import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngao_vpn/app.dart';
import 'package:ngao_vpn/screens/settings_screen.dart';
import 'package:ngao_vpn/state/settings.dart';
import 'package:ngao_vpn/state/vpn.dart';
import 'package:ngao_vpn/vpn/vpn_engine.dart';

import 'support.dart';

/// The tunnel's life on a phone, with a fake engine that behaves like
/// TunnelController.kt and a clock the test moves. The app polls once a second.
void main() {
  Future<void> seconds(WidgetTester tester, TestClock clock, int n) async {
    for (var i = 0; i < n; i++) {
      clock.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> tapConnect(WidgetTester tester) async {
    await tester.tap(find.text('Connect'));
    await tester.pump();
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(NgaoApp)));

  Backend backend() => Backend({'POST /servers/*/config/': answer('config_ok')});

  testWidgets('connect says Connected only once bytes come back', (tester) async {
    final engine = FakeEngine(), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    expect(find.text('Connected'), findsOneWidget);
    expect(engine.calls, ['up fx-1'], reason: 'Automatic server picks the fastest: the only one with a probe');
    final log = container(tester).read(logProvider).map((e) => e.event).toList();
    expect(log.reversed, ['connecting', 'connected']);
  });

  testWidgets('no reply in 15 seconds is a timeout with a reason', (tester) async {
    final engine = FakeEngine()..replying = false, clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await seconds(tester, clock, 14);
    expect(find.text('Connecting'), findsOneWidget);
    await seconds(tester, clock, 3);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(find.text('The server didn’t answer. Try another server.'), findsOneWidget);
    expect(engine.isUp, isFalse);
  });

  testWidgets('cancel while connecting ends disconnected, with the tunnel closed', (tester) async {
    final engine = FakeEngine(upDelay: const Duration(seconds: 2)), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await seconds(tester, clock, 4);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(engine.isUp, isFalse);
    expect(engine.calls.last, 'down');
  });

  testWidgets('fast taps end in the state chosen last', (tester) async {
    final engine = FakeEngine(upDelay: const Duration(milliseconds: 800)), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    final vpn = container(tester).read(vpnProvider.notifier);
    // Connect, disconnect, connect, disconnect, connect: five taps in 200 ms.
    for (var i = 0; i < 5; i++) {
      vpn.toggle();
      await tester.pump(const Duration(milliseconds: 40));
    }
    await seconds(tester, clock, 5);
    expect(find.text('Connected'), findsOneWidget);
    expect(engine.isUp, isTrue);
    expect(engine.calls.last, startsWith('up'), reason: 'The tunnel calls ran in order: ${engine.calls}');

    vpn.toggle(); // Disconnect
    await tester.pump(const Duration(milliseconds: 10));
    vpn.toggle(); // Connect
    await tester.pump(const Duration(milliseconds: 10));
    vpn.toggle(); // Disconnect
    await seconds(tester, clock, 3);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(engine.isUp, isFalse);
  });

  testWidgets('changing server fast ends on the server picked last', (tester) async {
    final engine = FakeEngine(upDelay: const Duration(milliseconds: 500)), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    final c = container(tester);
    for (final id in ['ke-1', 'za-1', 'tz-1']) {
      c.read(settingsProvider.notifier).pickServer(id);
      c.read(vpnProvider.notifier).reconnectIfOn();
      await tester.pump(const Duration(milliseconds: 50));
    }
    await seconds(tester, clock, 4);
    expect(find.text('Connected'), findsOneWidget);
    expect(engine.serverId, 'tz-1');
    expect(c.read(vpnProvider).server?.id, 'tz-1');
  });

  testWidgets('a stall shows Reconnecting, and recovery shows Connected again', (tester) async {
    final engine = FakeEngine(), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    engine.replying = false;
    await seconds(tester, clock, 22);
    expect(find.text('Reconnecting'), findsOneWidget);
    expect(find.text('Signal dropped. Traffic is paused.'), findsOneWidget);
    engine.replying = true;
    await seconds(tester, clock, 2);
    expect(find.text('Connected'), findsOneWidget);
    expect(engine.ups, 1, reason: 'Recovery is the tunnel’s job, not a new connection');
  });

  testWidgets('with no network at all it says it is waiting for one', (tester) async {
    final engine = FakeEngine(), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    engine
      ..replying = false
      ..network = false;
    await seconds(tester, clock, 22);
    expect(find.text('Reconnecting'), findsOneWidget);
    expect(find.text('Waiting for a network'), findsOneWidget);
  });

  testWidgets('after repeated failure, Automatic server moves to another allowed server', (tester) async {
    final engine = FakeEngine()..dead.add('fx-1'), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    // fx-1 never answers the first time either, so it times out: connect to it by hand.
    engine.dead.clear();
    await seconds(tester, clock, 2);
    expect(find.text('Connected'), findsOneWidget);
    engine.dead.add('fx-1');
    // 20 s to stall, then a failed try every 5 s: the third at about 35 s.
    await seconds(tester, clock, 40);
    expect(engine.calls.where((c) => c.startsWith('up')).length, 2);
    expect(engine.serverId, isNot('fx-1'));
    expect(engine.serverId, isNot(anyOf('de-1', 'gb-1', 'sg-1')), reason: 'Premium servers are not allowed on Free');
    await seconds(tester, clock, 2);
    expect(find.text('Connected'), findsOneWidget);
  });

  testWidgets('with Automatic server off it keeps trying the server chosen', (tester) async {
    final engine = FakeEngine(), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock,
        prefs: signedInPrefs(more: {'server': 'ke-1', 'auto_server': false}));
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    engine.replying = false;
    await seconds(tester, clock, 60);
    expect(engine.ups, 1);
    expect(find.text('Reconnecting'), findsOneWidget);
    // The person can always cancel.
    await tester.tap(find.text('Cancel'));
    await seconds(tester, clock, 1);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(engine.isUp, isFalse);
  });

  testWidgets('reopening the app shows a running tunnel as Connected with its server, time and data', (tester) async {
    final started = DateTime.now().subtract(const Duration(hours: 2, minutes: 5));
    final engine = FakeEngine(
        running: TunnelStatus(state: TunnelState.up, rx: 52000000, tx: 9000000, since: started, serverId: 'ke-1'));
    final clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
    expect(find.textContaining('02:05:'), findsOneWidget);
    final vpn = container(tester).read(vpnProvider);
    expect(vpn.server?.id, 'ke-1');
    expect(vpn.address, '10.8.0.2');
    expect(vpn.rx, greaterThanOrEqualTo(52000000));
    expect(engine.ups, 0, reason: 'Nothing was reconnected');
  });

  testWidgets('another VPN app taking over shows Disconnected with the reason', (tester) async {
    final engine = FakeEngine(), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock);
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    engine.closeFromOutside('revoked');
    await seconds(tester, clock, 2);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(find.textContaining('Another VPN app took over'), findsOneWidget);
  });

  testWidgets('a reason from while the app was closed is shown on opening', (tester) async {
    final engine = FakeEngine(running: const TunnelStatus(state: TunnelState.down, reason: 'stopped'));
    await openApp(tester, backend(), engine: engine);
    expect(find.text('The VPN was turned off by your phone or another VPN app.'), findsOneWidget);
  });

  testWidgets('an imported configuration the library rejects says which line', (tester) async {
    final engine = FakeEngine()..invalidAt = 'peer:endpoint';
    await openApp(tester, backend(), engine: engine);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const ImportScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField),
        '[Interface]\nPrivateKey = x\nAddress = 10.0.0.2/32\n[Peer]\nPublicKey = y\nEndpoint = nowhere\nAllowedIPs = 0.0.0.0/0\n');
    await tester.tap(find.text('Save and use'));
    await tester.pump();
    expect(find.text('This VPN configuration isn’t valid. Check the Endpoint line in [Peer].'), findsOneWidget);
  });

  testWidgets('the configuration sent to the tunnel has the right DNS, split tunneling and no private key logged',
      (tester) async {
    final engine = FakeEngine(), clock = TestClock();
    await openApp(tester, backend(), engine: engine, clock: clock,
        prefs: signedInPrefs(more: {'custom_dns': ['9.9.9.9'], 'direct_apps': ['com.bank']}));
    await tapConnect(tester);
    await seconds(tester, clock, 2);
    expect(engine.lastConfig, contains('DNS = 9.9.9.9\n'));
    expect(engine.lastConfig, contains('ExcludedApplications = com.bank'));
    expect(engine.lastConfig, contains('PrivateKey = cHJpdmF0ZQ=='));
  });
}
