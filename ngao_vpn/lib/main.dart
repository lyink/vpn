import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/firebase.dart';
import 'state/settings.dart';

Future<void> main() async {
  // A release build is always the live app. The Android build already stops
  // without API_BASE_URL; this catches any other way of building one.
  if (kReleaseMode && AppConfig.demo) {
    throw StateError('This release build has no API_BASE_URL, so it would be the demo. Build it again with '
        '--dart-define=API_BASE_URL=https://<your API>/v1');
  }
  WidgetsFlutterBinding.ensureInitialized();
  await AppFirebase.start();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(prefs)],
    child: const NgaoApp(),
  ));
}
