import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/data.dart';
import '../widgets/common.dart';
import '../widgets/states.dart';

/// GET /payments/
class PaymentsScreen extends ConsumerWidget {
  const PaymentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final payments = ref.watch(paymentsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.payments)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(paymentsProvider.future).then((_) {}, onError: (_) {}),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          if (AppConfig.demo)
            Align(alignment: AlignmentDirectional.centerStart, child: DemoChip(s.demoData)),
          const SizedBox(height: 8),
          AsyncBody<List<Payment>>(
            value: payments,
            onRetry: () => ref.invalidate(paymentsProvider),
            isEmpty: (list) => list.isEmpty,
            empty: StateMessage(icon: Icons.receipt_long_rounded, text: s.noPayments),
            data: (list) => Column(children: [
              for (final p in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: NgaoCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.plan(s.sw), style: T.row()),
                          Text(s.date(p.created), style: T.small(c.soft)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${p.currency} ${money(p.amount)}',
                            style: T.number(16, p.refunded ? c.soft : null)
                                .copyWith(decoration: p.refunded ? TextDecoration.lineThrough : null)),
                        Text(p.refunded ? s.refunded : s.paid,
                            style: T.small(p.refunded ? c.goldText : c.accentText).copyWith(fontWeight: FontWeight.w600)),
                      ]),
                    ]),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
