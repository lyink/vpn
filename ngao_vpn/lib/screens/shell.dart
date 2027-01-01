import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import '../state/data.dart';
import '../state/push.dart';
import '../state/settings.dart';
import '../widgets/beads.dart';
import 'home_screen.dart';
import 'premium_screen.dart';
import 'profile_screen.dart';
import 'servers_screen.dart';
import 'statistics_screen.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back on screen: the plan, today's data or the servers may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(refresherProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(pushProvider); // Tells the backend where to send notifications while signed in
    final tab = ref.watch(tabProvider);
    return PopScope(
      canPop: tab == TabNotifier.home,
      onPopInvokedWithResult: (did, _) {
        if (!did) ref.read(tabProvider.notifier).go(TabNotifier.home);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: KeyedSubtree(
                  key: ValueKey(tab),
                  child: switch (tab) {
                    TabNotifier.servers => const ServersScreen(),
                    TabNotifier.statistics => const StatisticsScreen(),
                    TabNotifier.premium => const PremiumScreen(),
                    TabNotifier.profile => const ProfileScreen(),
                    _ => const HomeScreen(),
                  },
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _NavBar(tab: tab, onTap: ref.read(tabProvider.notifier).go),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.tab, required this.onTap});
  final int tab;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final names = [s.home, s.servers, s.statistics, 'Premium', s.profile];
    const icons = [Icons.home_outlined, Icons.dns_outlined, Icons.bar_chart_rounded, null, Icons.person_outline_rounded];
    return Container(
      decoration:
          BoxDecoration(color: c.bg2, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Stack(children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 4,
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    alignment: AlignmentDirectional(tab / 2 - 1, 0),
                    child: FractionallySizedBox(
                      widthFactor: .2,
                      child: Center(
                        child: Container(
                          width: 34,
                          height: 4,
                          decoration: const BoxDecoration(
                            color: NgaoColors.emerald,
                            borderRadius: BorderRadius.vertical(bottom: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(children: [
                  for (var i = 0; i < 5; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == tab,
                        label: names[i],
                        excludeSemantics: true,
                        onTap: () => onTap(i),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (i != tab) HapticFeedback.selectionClick();
                            onTap(i);
                          },
                          child: SizedBox(
                            height: 72,
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              if (icons[i] case final icon?)
                                Icon(icon, size: 26, color: i == tab ? c.accentText : c.soft)
                              else
                                Padding(
                                  padding: const EdgeInsets.all(1),
                                  child: ShieldIcon(width: 18, stroke: 5, color: i == tab ? c.accentText : c.soft),
                                ),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(names[i],
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: i == tab ? FontWeight.w700 : FontWeight.w500,
                                        color: i == tab ? c.accentText : c.soft)),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
