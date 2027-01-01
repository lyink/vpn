import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngao_vpn/app.dart';
import 'package:ngao_vpn/state/push.dart';
import 'package:ngao_vpn/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

class FakePush implements PushService {
  final _tokens = StreamController<String>.broadcast();
  int registers = 0, unregisters = 0;
  @override
  Future<void> register() async {
    registers++;
    _tokens.add('fcm-token-1');
  }

  @override
  Future<void> unregister() async => unregisters++;
  @override
  Stream<String> get tokens => _tokens.stream;
}

void main() {
  testWidgets('signed in: the token goes to the backend, again on a language change; signing out unregisters',
      (tester) async {
    final backend = Backend();
    final bodies = <Map<String, dynamic>>[];
    backend.routes['PUT /push/'] = (r) {
      bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
      return json(204, null);
    };
    final fake = FakePush();
    SharedPreferences.setMockInitialValues(signedInPrefs());
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [...liveOverrides(prefs, backend), pushServiceProvider.overrideWithValue(fake)],
      child: const NgaoApp(),
    ));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(fake.registers, 1);
    expect(bodies, [
      {'token': 'fcm-token-1', 'lang': 'en'},
    ]);

    final c = ProviderScope.containerOf(tester.element(find.byType(NgaoApp)));
    c.read(settingsProvider.notifier).setLang('sw');
    await tester.pump(const Duration(milliseconds: 200));
    expect(bodies.last, {'token': 'fcm-token-1', 'lang': 'sw'});

    c.read(accountProvider.notifier).clear();
    await tester.pump(const Duration(seconds: 1));
    expect(fake.unregisters, greaterThanOrEqualTo(1));
  });

  testWidgets('in the demo there is no push at all', (tester) async {
    SharedPreferences.setMockInitialValues(signedInPrefs());
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(c.read(pushServiceProvider), isNull, reason: 'AppFirebase never starts in the demo');
  });
}
