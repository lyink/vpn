import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ngao_vpn/app.dart';
import 'package:ngao_vpn/core/theme.dart';
import 'package:ngao_vpn/data/models.dart';
import 'package:ngao_vpn/data/repository.dart';
import 'package:ngao_vpn/data/secrets.dart';
import 'package:ngao_vpn/state/data.dart';
import 'package:ngao_vpn/state/settings.dart';
import 'package:ngao_vpn/vpn/vpn_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A response captured from the running backend, in test/fixtures.
/// In the backend, `python manage.py capture_fixtures ../ngao_vpn/test/fixtures` makes them again.
({int status, Object? body}) fixture(String name) {
  final j = jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;
  return (status: j['status'] as int, body: j['body']);
}

typedef Answer = FutureOr<http.Response> Function(http.Request request);

http.Response json(int status, Object? body) => http.Response.bytes(
    body == null ? const [] : utf8.encode(jsonEncode(body)), status,
    headers: {'content-type': 'application/json'});

Answer answer(String name) => (_) {
      final f = fixture(name);
      return json(f.status, f.body);
    };

/// Throws what a phone with no network gets.
Answer get noNetwork => (_) => throw const SocketException('Network is unreachable');

/// A fake backend. Routes are like 'GET /me/' and can be changed during a test.
class Backend {
  Backend([Map<String, Answer>? routes]) : routes = {...defaults, ...?routes};

  static Map<String, Answer> get defaults => {
        'GET /me/': answer('me_free'),
        'GET /servers/': answer('servers'),
        'GET /usage/': answer('usage_free'),
        'GET /plans/': answer('plans'),
        'GET /devices/': answer('devices'),
        'GET /payments/': answer('payments'),
        'GET /pages/privacy/': answer('page'),
        'POST /auth/logout/': (_) => json(204, null),
      };

  final Map<String, Answer> routes;
  final calls = <String>[];

  /// Every request's Authorization header, to check what was sent.
  final auth = <String?>[];

  late final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/v1', '');
    final key = '${request.method} ${RegExp(r'^/servers/[^/]+/config/$').hasMatch(path) ? '/servers/*/config/' : path}';
    calls.add(key);
    auth.add(request.headers['Authorization']);
    final route = routes[key];
    if (route == null) return json(404, {'detail': 'No route for $key in the test'});
    return route(request);
  });

  int count(String key) => calls.where((c) => c == key).length;
}

/// A tunnel that replies until told to stop.
class FakeEngine implements VpnEngine {
  bool isUp = false, replying = true;
  int rx = 0, tx = 0, ups = 0;
  String? lastConfig;

  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<({String privateKey, String publicKey})> newKeys() async =>
      (privateKey: 'cHJpdmF0ZQ==', publicKey: 'cHVibGlj');
  @override
  Future<void> up(String wgQuickConfig) async {
    lastConfig = wgQuickConfig;
    ups++;
    isUp = true;
    rx = 1000;
    tx = 1000;
  }

  @override
  Future<void> down() async => isUp = false;
  @override
  Future<TunnelStats> stats() async {
    if (isUp) {
      tx += 2000;
      if (replying) rx += 5000;
    }
    return TunnelStats(up: isUp, rx: rx, tx: tx);
  }

  @override
  Future<List<InstalledApp>> apps() async => const [];
  @override
  Future<void> openSystemVpnSettings() async {}
}

/// A clock the test moves by hand.
class TestClock {
  DateTime now = DateTime(2026, 12, 31, 10);
  DateTime call() => now;
  void add(Duration d) => now = now.add(d);
}

Map<String, Object> signedInPrefs({bool premium = false, String lang = 'en', Map<String, Object> more = const {}}) => {
      'onboarded': true,
      'lang': lang,
      'account': jsonEncode({'name': 'Fixture Free', 'email': null, 'phone': '+255700000001', 'premium': premium}),
      ...more,
    };

/// Everything a live (non-demo) run needs, with the backend and tunnel faked.
List<Override> liveOverrides(SharedPreferences prefs, Backend backend,
        {FakeEngine? engine, TestClock? clock, MemorySecrets? secrets}) =>
    [
      prefsProvider.overrideWithValue(prefs),
      secretsProvider.overrideWithValue(secrets ?? (MemorySecrets()..write(Secrets.token, 'test-token'))),
      engineProvider.overrideWithValue(engine ?? FakeEngine()),
      if (clock != null) clockProvider.overrideWithValue(clock.call),
      repositoryProvider.overrideWith((ref) => ApiRepository('https://api.test/v1', ref.watch(secretsProvider),
          client: backend.client, probe: (s) async => s.probeHost == null ? null : 30, onSessionEnded: () => ref.read(sessionEndedProvider.notifier).end())),
    ];

/// The whole app, past the splash screen.
Future<void> openApp(WidgetTester tester, Backend backend,
    {Map<String, Object>? prefs, FakeEngine? engine, TestClock? clock, MemorySecrets? secrets, Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefs ?? signedInPrefs());
  final p = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
      overrides: liveOverrides(p, backend, engine: engine, clock: clock, secrets: secrets), child: const NgaoApp()));
  await tester.pump(const Duration(seconds: 2)); // Splash
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

/// One screen on its own, in [lang].
Future<void> openScreen(WidgetTester tester, Backend backend, Widget screen,
    {String lang = 'en', bool premium = false, Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(signedInPrefs(lang: lang, premium: premium));
  final p = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: liveOverrides(p, backend),
    child: MaterialApp(
      theme: ngaoTheme(Brightness.dark),
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('sw')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: screen),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}
