import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngao_vpn/app.dart';
import 'package:ngao_vpn/core/config.dart';
import 'package:ngao_vpn/data/repository.dart';
import 'package:ngao_vpn/vpn/vpn_engine.dart';
import 'package:ngao_vpn/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// These run in demo mode. The rings never stop moving, so they step the clock
/// with pump() and don't use pumpAndSettle().
Future<void> open(WidgetTester tester, Map<String, Object> saved) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
      ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: const NgaoApp()));
  await tester.pump(const Duration(seconds: 2)); // Splash
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1)); // Server list
}

Map<String, Object> signedIn([Map<String, Object> more = const {}]) => {
      'onboarded': true,
      'account': jsonEncode({'name': 'Asha Mushi', 'email': 'asha@example.com', 'premium': false}),
      ...more,
    };

void main() {
  testWidgets('a new person sees onboarding, then sign-in', (tester) async {
    await open(tester, {});
    expect(find.text('Secure Your Connection'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('one tap connects and another disconnects', (tester) async {
    await open(tester, signedIn());
    expect(find.text('Disconnected'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.text('Connecting'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Connected'), findsOneWidget);
    await tester.tap(find.text('Disconnect'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Disconnected'), findsOneWidget);
  });

  testWidgets('cancelling while connecting stays disconnected', (tester) async {
    await open(tester, signedIn());
    await tester.tap(find.text('Connect'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Disconnected'), findsOneWidget);
  });

  testWidgets('works in Kiswahili and light mode on a small phone', (tester) async {
    await open(tester, signedIn({'lang': 'sw', 'theme': 'light'}));
    tester.view.physicalSize = const Size(320, 568);
    await tester.pump();
    expect(find.text('Unganisha'), findsOneWidget);
    for (final tab in ['Seva', 'Takwimu', 'Premium', 'Wasifu', 'Nyumbani']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('with no API_BASE_URL nothing goes to the network', (tester) async {
    expect(AppConfig.demo, isTrue);
    await open(tester, signedIn());
    final container = ProviderScope.containerOf(tester.element(find.byType(NgaoApp)));
    expect(container.read(repositoryProvider), isA<DemoRepository>());
    expect(container.read(engineProvider), isA<DemoEngine>());
    expect(find.text('182 MB of 500 MB'), findsOneWidget);
  });
}
