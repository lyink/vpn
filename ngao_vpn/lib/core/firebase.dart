import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'config.dart';

/// Crash reports and push notifications through Firebase.
///
/// Off in the demo, which must make no network calls, and on platforms with no
/// Firebase app yet (iOS). Crash reports go only from release builds and carry
/// no user id. The app works the same if Firebase can't start.
class AppFirebase {
  static bool ready = false;

  static Future<void> start() async {
    if (AppConfig.demo || !Platform.isAndroid) return;
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(kReleaseMode);
      FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
      ready = true;
    } catch (e) {
      // No crash reports or push, but everything else works.
      if (kDebugMode) debugPrint('Firebase did not start: ${e.runtimeType}');
    }
  }
}
