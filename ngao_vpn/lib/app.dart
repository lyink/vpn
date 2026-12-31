import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/strings.dart';
import 'core/theme.dart';
import 'screens/auth_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/shell.dart';
import 'screens/splash_screen.dart';
import 'state/data.dart';
import 'state/settings.dart';

/// For messages that outlive the screen they started on.
final messengerKey = GlobalKey<ScaffoldMessengerState>();
final navigatorKey = GlobalKey<NavigatorState>();

class NgaoApp extends ConsumerWidget {
  const NgaoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (theme, lang) = ref.watch(settingsProvider.select((s) => (s.theme, s.lang)));
    ref.listen(sessionEndedProvider, (before, ended) {
      if (!ended) return;
      ref.read(sessionEndedProvider.notifier).seen();
      navigatorKey.currentState?.popUntil((route) => route.isFirst); // Close Devices and the like
      messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S(lang == 'sw').sessionEnded)));
    });
    return MaterialApp(
      title: 'NgaoVPN',
      scaffoldMessengerKey: messengerKey,
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ngaoTheme(Brightness.light),
      darkTheme: ngaoTheme(Brightness.dark),
      themeMode: theme,
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('sw')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: context.c.bg2),
          child: child!,
        );
      },
      home: const _Gate(),
    );
  }
}

/// Splash, then onboarding once, then sign-in, then the app.
class _Gate extends ConsumerStatefulWidget {
  const _Gate();
  @override
  ConsumerState<_Gate> createState() => _GateState();
}

class _GateState extends ConsumerState<_Gate> {
  bool _splash = true;

  @override
  Widget build(BuildContext context) {
    final onboarded = ref.watch(settingsProvider.select((s) => s.onboarded));
    final signedIn = ref.watch(accountProvider.select((a) => a != null));
    final Widget page;
    if (_splash) {
      page = SplashScreen(onDone: () => setState(() => _splash = false));
    } else if (!onboarded) {
      page = const OnboardingScreen();
    } else if (!signedIn) {
      page = const AuthScreen();
    } else {
      page = const Shell();
    }
    return AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: page);
  }
}
