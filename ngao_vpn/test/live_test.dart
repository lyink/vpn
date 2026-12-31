import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngao_vpn/data/secrets.dart';
import 'package:ngao_vpn/screens/devices_screen.dart';
import 'package:ngao_vpn/screens/info_screen.dart';
import 'package:ngao_vpn/screens/payments_screen.dart';
import 'package:ngao_vpn/screens/premium_screen.dart';

import 'support.dart';

/// The app against a fake backend that answers with captured responses.
/// The rings never stop moving, so these step the clock with pump().
void main() {
  Future<void> tick(WidgetTester tester, TestClock clock, int seconds) async {
    for (var i = 0; i < seconds; i++) {
      clock.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> connect(WidgetTester tester) async {
    await tester.tap(find.text('Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('Home', () {
    testWidgets('shows today’s data against the daily limit', (tester) async {
      await openApp(tester, Backend());
      expect(find.text('Today’s data'), findsOneWidget);
      expect(find.text('123 MB of 500 MB'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('Premium has no daily limit', (tester) async {
      await openApp(tester, Backend({'GET /me/': answer('me_premium'), 'GET /usage/': answer('usage_premium')}),
          prefs: signedInPrefs(premium: true));
      expect(find.text('123 MB'), findsOneWidget);
      expect(find.text('No daily limit'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('offline usage says so', (tester) async {
      await openApp(tester, Backend({'GET /usage/': noNetwork}));
      expect(find.textContaining('No internet connection'), findsOneWidget);
    });

    testWidgets('a used-up limit shows the backend’s words and offers Upgrade', (tester) async {
      final backend = Backend({'POST /servers/*/config/': answer('config_limit'), 'GET /usage/': answer('usage_over')});
      await openApp(tester, backend);
      await connect(tester);
      expect(find.text('Disconnected'), findsOneWidget);
      expect(find.textContaining('You’ve used today’s free data. It starts again at midnight'), findsOneWidget);
      expect(find.text('Today’s free data is used up'), findsOneWidget);
      await tester.tap(find.text('Upgrade'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Carry the full shield'), findsOneWidget);
      expect(find.text('1 month'), findsOneWidget);
    });

    testWidgets('a Premium server refused after Premium ended offers Upgrade', (tester) async {
      // The phone still thinks it has Premium; the backend knows better.
      final backend = Backend({'POST /servers/*/config/': answer('config_premium')});
      await openApp(tester, backend,
          prefs: signedInPrefs(premium: true, more: {'server': 'de-1', 'auto_server': false}));
      expect(find.text('Germany'), findsWidgets);
      await connect(tester);
      expect(find.text('This server is for Premium.'), findsOneWidget);
      expect(find.text('Upgrade'), findsOneWidget);
      expect(backend.count('GET /me/'), greaterThanOrEqualTo(1));
    });

    testWidgets('a busy server shows its words without Upgrade', (tester) async {
      await openApp(tester, Backend({'POST /servers/*/config/': answer('config_busy')}));
      await connect(tester);
      expect(find.text('This server isn’t available right now. Try another one.'), findsOneWidget);
      expect(find.text('Upgrade'), findsNothing);
    });
  });

  group('While connected', () {
    testWidgets('reaching the daily limit disconnects and says why', (tester) async {
      final engine = FakeEngine(), clock = TestClock();
      final backend = Backend({'POST /servers/*/config/': answer('config_ok')});
      await openApp(tester, backend, engine: engine, clock: clock);
      await connect(tester);
      expect(find.text('Connected'), findsOneWidget);
      expect(engine.lastConfig, contains('Endpoint = fx1.example.com:51820'));

      // The server drops the phone: bytes go out, nothing comes back.
      backend.routes['GET /usage/'] = answer('usage_over');
      engine.replying = false;
      await tick(tester, clock, 25);
      expect(find.text('Disconnected'), findsOneWidget);
      expect(find.textContaining('so the VPN disconnected'), findsOneWidget);
      expect(find.text('Upgrade'), findsOneWidget);
      expect(engine.isUp, isFalse);
    });

    testWidgets('the limit is noticed within a minute even before the link stalls', (tester) async {
      final engine = FakeEngine(), clock = TestClock();
      final backend = Backend({'POST /servers/*/config/': answer('config_ok')});
      await openApp(tester, backend, engine: engine, clock: clock);
      await connect(tester);
      final before = backend.count('GET /usage/');
      backend.routes['GET /usage/'] = answer('usage_over');
      await tick(tester, clock, 30);
      expect(find.text('Connected'), findsOneWidget);
      expect(backend.count('GET /usage/'), before, reason: 'At most once a minute');
      await tick(tester, clock, 31);
      expect(find.textContaining('so the VPN disconnected'), findsOneWidget);
    });

    testWidgets('Premium ending on a Premium server disconnects and says why', (tester) async {
      final engine = FakeEngine(), clock = TestClock();
      final backend = Backend({
        'GET /me/': answer('me_premium'),
        'GET /usage/': answer('usage_premium'),
        'POST /servers/*/config/': answer('config_ok'),
      });
      await openApp(tester, backend,
          engine: engine, clock: clock, prefs: signedInPrefs(premium: true, more: {'server': 'de-1', 'auto_server': false}));
      await connect(tester);
      expect(find.text('Connected'), findsOneWidget);
      backend.routes['GET /me/'] = answer('me_free');
      backend.routes['GET /usage/'] = answer('usage_free');
      engine.replying = false;
      await tick(tester, clock, 25);
      expect(find.textContaining('Your Premium has ended'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget, reason: 'The plan chip follows the account');
    });

    testWidgets('when the tunnel blocks the check, it asks outside the tunnel', (tester) async {
      final engine = FakeEngine(), clock = TestClock();
      final backend = Backend({'POST /servers/*/config/': answer('config_ok')});
      await openApp(tester, backend, engine: engine, clock: clock);
      await connect(tester);
      Answer blockedWhileUp(String name) => (r) => engine.isUp ? noNetwork(r) : answer(name)(r);
      backend.routes['GET /me/'] = blockedWhileUp('me_free');
      backend.routes['GET /usage/'] = blockedWhileUp('usage_over');
      engine.replying = false;
      await tick(tester, clock, 30);
      expect(find.text('Reconnecting'), findsOneWidget, reason: 'The check through the tunnel got no answer');
      await tick(tester, clock, 40);
      expect(engine.isUp, isFalse);
      expect(find.textContaining('so the VPN disconnected'), findsOneWidget);
    });

    testWidgets('when access is fine but the link is dead, it connects again', (tester) async {
      final engine = FakeEngine(), clock = TestClock();
      final backend = Backend({'POST /servers/*/config/': answer('config_ok')});
      await openApp(tester, backend, engine: engine, clock: clock);
      await connect(tester);
      backend.routes['GET /me/'] = (r) => engine.isUp ? noNetwork(r) : answer('me_free')(r);
      engine.replying = false;
      await tick(tester, clock, 62);
      engine.replying = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(engine.ups, 2);
      expect(find.text('Connected'), findsOneWidget);
    });
  });

  group('Session', () {
    testWidgets('a 401 disconnects, forgets the token and goes to sign-in', (tester) async {
      final engine = FakeEngine(), clock = TestClock();
      final secrets = MemorySecrets()..write(Secrets.token, 'old-token');
      final backend = Backend({'POST /servers/*/config/': answer('config_ok')});
      await openApp(tester, backend, engine: engine, clock: clock, secrets: secrets);
      await connect(tester);
      expect(find.text('Connected'), findsOneWidget);

      backend.routes['GET /me/'] = answer('unauthorized');
      clock.add(const Duration(minutes: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('You’ve been signed out. Please sign in again.'), findsOneWidget);
      expect(engine.isUp, isFalse);
      expect(await secrets.read(Secrets.token), isNull);
    });

    testWidgets('a 401 on a pushed page closes it too', (tester) async {
      final backend = Backend({'GET /devices/': answer('unauthorized')});
      await openApp(tester, backend);
      await tester.tap(find.text('Profile'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Manage devices'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.byType(DevicesScreen), findsNothing);
    });

    testWidgets('coming back to the app refreshes at most once a minute', (tester) async {
      final clock = TestClock(), backend = Backend();
      await openApp(tester, backend, clock: clock);
      int all() => backend.count('GET /me/') + backend.count('GET /usage/') + backend.count('GET /servers/');
      final start = (backend.count('GET /me/'), backend.count('GET /usage/'), backend.count('GET /servers/'));

      Future<void> resume() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      await resume();
      expect((backend.count('GET /me/'), backend.count('GET /usage/'), backend.count('GET /servers/')),
          (start.$1 + 1, start.$2 + 1, start.$3 + 1));
      final once = all();
      clock.add(const Duration(seconds: 30));
      await resume();
      expect(all(), once, reason: 'Too soon');
      clock.add(const Duration(seconds: 31));
      await resume();
      expect(all(), once + 3);
    });
  });

  for (final lang in ['en', 'sw']) {
    final sw = lang == 'sw';
    String t(String en, String swahili) => sw ? swahili : en;

    group('Manage devices ($lang)', () {
      testWidgets('marks this phone and asks before removing another', (tester) async {
        final backend = Backend();
        final other = (fixture('devices').body! as List).cast<Map<String, dynamic>>().firstWhere((d) => d['this_phone'] != true);
        final remove = 'DELETE /devices/${other['id']}/';
        backend.routes[remove] = answer('device_delete');
        await openScreen(tester, backend, const DevicesScreen(), lang: lang);
        expect(find.text(t('This phone', 'Simu hii')), findsOneWidget);
        expect(find.text(t('Phone 1', 'Simu 1')), findsOneWidget);
        expect(find.text(t('To remove this phone, log out.', 'Kuondoa simu hii, toka kwenye akaunti.')), findsOneWidget);
        expect(find.text(t('Remove', 'Ondoa')), findsOneWidget, reason: 'Only the other phone can be removed');

        await tester.tap(find.text(t('Remove', 'Ondoa')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(t('Remove this phone?', 'Ondoa simu hii?')), findsOneWidget);
        await tester.tap(find.text(t('Cancel', 'Ghairi')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(backend.count(remove), 0);

        await tester.tap(find.text(t('Remove', 'Ondoa')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text(t('Remove', 'Ondoa')).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(backend.count(remove), 1);
        expect(find.text(t('Phone removed.', 'Simu imeondolewa.')), findsOneWidget);
        expect(backend.count('GET /devices/'), 2, reason: 'The list loads again');
      });

      testWidgets('empty, offline, error and loading', (tester) async {
        final backend = Backend({'GET /devices/': (_) => json(200, [])});
        await openScreen(tester, backend, const DevicesScreen(), lang: lang);
        expect(find.textContaining(t('No phones yet.', 'Bado hakuna simu.')), findsOneWidget);

        backend.routes['GET /devices/'] = noNetwork;
        await tester.tap(find.byType(RefreshIndicator), warnIfMissed: false);
        await openScreen(tester, backend, const DevicesScreen(), lang: lang);
        expect(find.textContaining(t('No internet connection', 'Hakuna intaneti')), findsOneWidget);
        expect(find.text(t('Try again', 'Jaribu tena')), findsOneWidget);

        backend.routes['GET /devices/'] = (_) => json(500, {'detail': 'The problem is on our side. Try again in a minute.'});
        await tester.tap(find.text(t('Try again', 'Jaribu tena')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('The problem is on our side. Try again in a minute.'), findsOneWidget);

        final never = Completer<void>();
        backend.routes['GET /devices/'] = (_) async {
          await never.future;
          return json(200, []);
        };
        await tester.tap(find.text(t('Try again', 'Jaribu tena')));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.pump(const Duration(seconds: 16)); // The app's own timeout
        expect(find.textContaining(t('No internet connection', 'Hakuna intaneti')), findsOneWidget);
      });
    });

    group('Payment history ($lang)', () {
      testWidgets('lists paid and refunded payments', (tester) async {
        await openScreen(tester, Backend(), const PaymentsScreen(), lang: lang);
        expect(find.text(t('1 month', 'Mwezi 1')), findsOneWidget);
        expect(find.text(t('1 week', 'Wiki 1')), findsOneWidget);
        expect(find.text('TZS 8,000'), findsOneWidget);
        expect(find.text(t('Paid', 'Imelipwa')), findsOneWidget);
        expect(find.text(t('Refunded', 'Imerejeshwa')), findsOneWidget);
      });

      testWidgets('empty and offline', (tester) async {
        final backend = Backend({'GET /payments/': answer('payments_empty')});
        await openScreen(tester, backend, const PaymentsScreen(), lang: lang);
        expect(find.text(t('No payments yet.', 'Bado hakuna malipo.')), findsOneWidget);
        backend.routes['GET /payments/'] = noNetwork;
        await openScreen(tester, backend, const PaymentsScreen(), lang: lang);
        expect(find.textContaining(t('No internet connection', 'Hakuna intaneti')), findsOneWidget);
      });
    });

    group('Text pages ($lang)', () {
      testWidgets('shows headings and paragraphs', (tester) async {
        await openScreen(tester, Backend(), const InfoScreen(slug: 'privacy', title: 'Privacy'), lang: lang);
        // The backend has no Kiswahili text yet, so both show the English.
        expect(find.text('What we keep'), findsOneWidget);
        expect(find.bySemanticsLabel('What we keep'), findsOneWidget);
        expect(find.textContaining('[Draft.'), findsOneWidget);
      });

      testWidgets('an unpublished page is a friendly message, and offline says so', (tester) async {
        final backend = Backend({'GET /pages/terms/': answer('page_unpublished')});
        await openScreen(tester, backend, const InfoScreen(slug: 'terms', title: 'Terms'), lang: lang);
        expect(find.text(t('This page isn’t ready yet. Please check again later.',
            'Ukurasa huu bado haujawa tayari. Tafadhali angalia tena baadaye.')), findsOneWidget);
        expect(find.textContaining('No Page matches'), findsNothing);
        backend.routes['GET /pages/terms/'] = noNetwork;
        await openScreen(tester, backend, const InfoScreen(slug: 'terms', title: 'Terms'), lang: lang);
        expect(find.textContaining(t('No internet connection', 'Hakuna intaneti')), findsOneWidget);
      });
    });

    group('Premium ($lang)', () {
      testWidgets('lists the backend’s plans with the best value marked', (tester) async {
        await openScreen(tester, Backend(), const PremiumScreen(), lang: lang);
        for (final name in sw ? ['Siku 1', 'Wiki 1', 'Mwezi 1', 'Mwaka 1'] : ['1 day', '1 week', '1 month', '1 year']) {
          expect(find.text(name), findsOneWidget, reason: name);
        }
        expect(find.text(t('Best value', 'Nafuu zaidi')), findsOneWidget);
        expect(find.text(t('Subscribe for TZS 8,000', 'Jiunge kwa TZS 8,000')), findsOneWidget);
        expect(find.text(t('Billed every month', 'Hulipwa kila mwezi')), findsOneWidget);
        expect(find.text(t('TZS 6,164 a month', 'TZS 6,164 kwa mwezi')), findsOneWidget);
        await tester.tap(find.text(t('1 day', 'Siku 1')));
        await tester.pump();
        expect(find.text(t('Buy for TZS 500', 'Nunua kwa TZS 500')), findsOneWidget);
        expect(find.textContaining(t('Lasts 24 hours', 'Hudumu saa 24')), findsOneWidget);
      });

      testWidgets('no plans, and offline', (tester) async {
        final backend = Backend({'GET /plans/': (_) => json(200, [])});
        await openScreen(tester, backend, const PremiumScreen(), lang: lang);
        expect(find.textContaining(t('No plans are on sale', 'Hakuna vifurushi')), findsOneWidget);
        backend.routes['GET /plans/'] = noNetwork;
        await openScreen(tester, backend, const PremiumScreen(), lang: lang);
        expect(find.textContaining(t('No internet connection', 'Hakuna intaneti')), findsOneWidget);
      });
    });

    testWidgets('new screens fit a small phone ($lang)', (tester) async {
      for (final screen in [
        const DevicesScreen(),
        const PaymentsScreen(),
        const InfoScreen(slug: 'privacy', title: 'Privacy'),
        const PremiumScreen(),
      ]) {
        await openScreen(tester, Backend(), screen, lang: lang, size: const Size(320, 568));
        expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
      }
    });
  }

  testWidgets('Home and Statistics fit a small phone in Kiswahili with live data', (tester) async {
    await openApp(tester, Backend(), prefs: signedInPrefs(lang: 'sw'), size: const Size(320, 568));
    expect(find.text('123 MB kati ya 500 MB'), findsOneWidget);
    await tester.tap(find.text('Takwimu').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.scrollUntilVisible(find.text('kati ya 500 MB'), 200);
    expect(find.text('kati ya 500 MB'), findsOneWidget);
    expect(find.text('Kwenye simu hii'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('test/fixtures holds no tokens or keys', () {
    for (final f in Directory('test/fixtures').listSync().whereType<File>()) {
      final text = f.readAsStringSync();
      expect(text, isNot(contains('test-token')));
      expect(RegExp(r'"(token|preshared_key|server_public_key)":\s*"(?!REDACTED)').hasMatch(text), isFalse, reason: f.path);
    }
  });
}
