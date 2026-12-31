import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/data.dart';
import '../state/settings.dart';
import '../widgets/beads.dart';
import '../widgets/common.dart';
import '../widgets/states.dart';

class PremiumScreen extends ConsumerStatefulWidget {
  const PremiumScreen({super.key});
  @override
  ConsumerState<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends ConsumerState<PremiumScreen> {
  String? _code;

  /// The picked plan, or a month, or the first.
  Plan _picked(List<Plan> plans) =>
      plans.where((p) => p.code == _code).firstOrNull ?? plans.where((p) => p.days == 30).firstOrNull ?? plans.first;

  void _buy(Plan plan) {
    final account = ref.read(accountProvider);
    if (AppConfig.demo && account != null) {
      ref.read(accountProvider.notifier).set(account.withPremium(DateTime.now().add(Duration(days: plan.days))));
      say(context, context.s.demoPaid);
    } else {
      // Google Play Billing and StoreKit go here. See README.md.
      say(context, context.s.noBilling);
    }
  }

  /// What a plan costs over time, under its name.
  static String _note(S s, Plan p) {
    if (!p.renews) return s.oneTime;
    if (p.days >= 365) return s.perMonth(money((p.price * 30 / p.days).round()));
    return s.billed(s.every(p.days));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final plans = ref.watch(plansProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.fullShield, style: T.title()),
              const SizedBox(height: 6),
              Text('NgaoVPN Premium', style: T.body(c.soft)),
            ]),
          ),
          const SizedBox(width: 16),
          const BeadRingBox(size: 126, color: NgaoColors.gold, child: ShieldMark(width: 62, beads: NgaoColors.gold)),
        ]),
        const SizedBox(height: 18),
        for (final perk in s.perks)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(children: [
              Icon(Icons.check_rounded, size: 22, color: c.accentText),
              const SizedBox(width: 12),
              Expanded(child: Text(perk, style: T.body().copyWith(fontWeight: FontWeight.w500))),
            ]),
          ),
        const SizedBox(height: 10),
        AsyncBody<List<Plan>>(
          value: plans,
          onRetry: () => ref.invalidate(plansProvider),
          isEmpty: (list) => list.isEmpty,
          empty: StateMessage(icon: Icons.sell_outlined, text: s.noPlans),
          data: (list) => _plans(s, c, list),
        ),
      ],
    );
  }

  Widget _plans(S s, NgaoColors c, List<Plan> list) {
    final plan = _picked(list);
    final price = money(plan.price);
    // The cheapest per day is the best value, when there is a choice.
    final best = list.length < 2 ? null : list.reduce((a, b) => b.perDay < a.perDay ? b : a);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final p in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Semantics(
            inMutuallyExclusiveGroup: true,
            checked: p == plan,
            child: NgaoCard(
              border: p == plan ? NgaoColors.emerald : null,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              onTap: () => setState(() => _code = p.code),
              child: Row(children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: p == plan ? c.accentText : c.soft, width: p == plan ? 7 : 2),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(p.name(s.sw), style: T.row()),
                      if (p == best)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(color: NgaoColors.gold, borderRadius: BorderRadius.circular(11)),
                          child: Text(s.bestValue,
                              style:
                                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: NgaoColors.navy)),
                        ),
                    ]),
                    Text(_note(s, p), style: T.small(c.soft)),
                  ]),
                ),
                const SizedBox(width: 8),
                Text('${p.currency} ${money(p.price)}', style: T.number(17)),
              ]),
            ),
          ),
        ),
      const SizedBox(height: 8),
      NgaoButton(plan.renews ? s.subscribeFor(price) : s.buyFor(price), onTap: () => _buy(plan)),
      const SizedBox(height: 12),
      Text('${plan.renews ? s.renewTerms(price, s.every(plan.days)) : s.lastsTerms(plan.days)} ${s.storePays}',
          style: T.small(c.soft)),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.spaceBetween, children: [
        NgaoTextButton(s.manageSub, onTap: () => say(context, s.noBilling)),
        NgaoTextButton(s.restore, onTap: () => say(context, s.noBilling)),
      ]),
    ]);
  }
}
