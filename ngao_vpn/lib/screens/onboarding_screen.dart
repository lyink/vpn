import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import '../state/settings.dart';
import '../widgets/common.dart';
import '../widgets/illustrations.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _step = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _finish() => ref.read(settingsProvider.notifier).finishOnboarding();

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final last = _step == 2;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
            child: Row(children: [
              SizedBox(
                width: 212,
                child: Segmented<String>(
                  items: const {'en': 'English', 'sw': 'Kiswahili'},
                  value: s.sw ? 'sw' : 'en',
                  onChanged: ref.read(settingsProvider.notifier).setLang,
                ),
              ),
              const Spacer(),
              if (!last) NgaoTextButton(s.skip, color: c.soft, onTap: _finish),
            ]),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: 3,
              onPageChanged: (i) => setState(() => _step = i),
              itemBuilder: (context, i) {
                final (title, text) = s.onboarding[i];
                return Column(children: [
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        child: SizedBox(width: 390, height: 330, child: OnboardingArt(i)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(children: [
                      Text(title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 31, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -.9)),
                      const SizedBox(height: 12),
                      Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, height: 1.5, color: c.soft)),
                    ]),
                  ),
                  const SizedBox(height: 28),
                ]);
              },
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _step ? 28 : 8,
                height: 8,
                decoration: BoxDecoration(
                    color: i == _step ? NgaoColors.emerald : c.line, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: NgaoButton(
              last ? s.getStarted : s.next,
              onTap: last
                  ? _finish
                  : () => _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut),
            ),
          ),
        ]),
      ),
    );
  }
}
