import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../state/data.dart';
import '../state/settings.dart';
import '../state/vpn.dart';
import '../widgets/common.dart';
import '../widgets/speed_chart.dart';

enum _Range { minute, hour, day }

class StatisticsScreen extends ConsumerStatefulWidget {
  const StatisticsScreen({super.key});
  @override
  ConsumerState<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends ConsumerState<StatisticsScreen> {
  _Range _range = _Range.minute;
  Speed? _picked;

  List<Speed> _points(VpnState vpn) {
    final m = vpn.minutes;
    return switch (_range) {
      _Range.minute => vpn.seconds,
      _Range.hour => m.length <= 60 ? m : m.sublist(m.length - 60),
      // Half-hour averages once there is enough to average.
      _Range.day => m.length <= 60
          ? m
          : [
              for (var i = 0; i < m.length; i += 30)
                VpnNotifier.average(m.sublist(i, i + 30 > m.length ? m.length : i + 30)),
            ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final vpn = ref.watch(vpnProvider);
    final usage = ref.watch(usageProvider);
    final today = ref.watch(todayUsageProvider);
    final premium = ref.watch(accountProvider)?.premium ?? false;
    final limit = premium ? null : today.value?.dailyLimit;
    final shown = _picked ?? vpn.speed;
    final server = vpn.server;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Row(children: [
          Expanded(child: Text(s.statistics, style: T.title())),
          if (AppConfig.demo) DemoChip(s.demoData),
        ]),
        const SizedBox(height: 14),
        Text(s.connectedFor, style: T.section(c.soft).copyWith(fontWeight: FontWeight.w400)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(clock(vpn.elapsed), style: T.number(46).copyWith(height: 1.15, letterSpacing: -1.5)),
        ),
        const SizedBox(height: 18),
        NgaoCard(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                _speed(c, s.download, shown.down,
                    Container(width: 14, height: 4, decoration: BoxDecoration(color: c.accentText, borderRadius: BorderRadius.circular(2)))),
                _speed(
                    c,
                    s.upload,
                    shown.up,
                    Row(children: [
                      for (var i = 0; i < 3; i++)
                        Container(
                            width: 4,
                            height: 4,
                            margin: const EdgeInsets.only(right: 2),
                            decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle)),
                    ])),
              ]),
            ),
            const SizedBox(height: 8),
            SpeedChart(
              key: ValueKey(_range),
              points: _points(vpn),
              label: s.chart,
              empty: s.chartEmpty,
              onPick: (v) => setState(() => _picked = v),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Flexible(
                  child: Text(
                      switch (_range) { _Range.minute => s.minAgo, _Range.hour => s.hourAgo, _Range.day => s.dayAgo },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.soft)),
                ),
                const SizedBox(width: 8),
                Text(s.now, style: TextStyle(fontSize: 13, color: c.soft)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Segmented<_Range>(
                items: {_Range.minute: s.minute, _Range.hour: s.hour, _Range.day: s.day},
                value: _range,
                onChanged: (v) => setState(() {
                  _range = v;
                  _picked = null;
                }),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          _Total(s.downloaded, vpn.rx),
          const SizedBox(width: 12),
          _Total(s.uploaded, vpn.tx),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          _Total(
            s.usedToday,
            today.value?.today,
            note: limit == null
                ? (today.hasValue ? s.noLimit : null)
                : s.outOf('${bytes(limit).$1} ${bytes(limit).$2}'),
            failed: today.hasError && !today.isLoading,
            onRetry: () => ref.invalidate(dataUsageProvider),
          ),
          const SizedBox(width: 12),
          _Total(s.usedMonth, UsageNotifier.month(usage), note: s.onThisPhone),
        ]),
        SectionTitle(s.details),
        LinkRow(s.protocol, value: 'WireGuard'),
        LinkRow(s.server,
            value: !vpn.isOn ? s.notConnected : server == null ? s.importedConfig : '${server.city}, ${server.name(s.sw)}'),
        LinkRow(s.vpnIp, value: vpn.isOn ? vpn.address ?? '–' : '–'),
      ],
    );
  }

  Widget _speed(NgaoColors c, String label, double value, Widget key) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [key, const SizedBox(width: 7), Flexible(child: Text(label, style: T.small(c.soft)))]),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(text: value.toStringAsFixed(1), children: [
                TextSpan(text: ' Mbps', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.soft)),
              ]),
              style: T.number(26),
            ),
          ),
        ]),
      );
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.count, {this.note, this.failed = false, this.onRetry});
  final String label;

  /// Null while loading or after a failure.
  final int? count;
  final String? note;
  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final count = this.count;
    final (value, unit) = count == null ? (failed ? '–' : '…', '') : bytes(count);
    return Expanded(
      child: NgaoCard(
        onTap: failed ? onRetry : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: T.small(context.c.soft)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              TextSpan(text: value, children: [
                if (unit.isNotEmpty)
                  TextSpan(
                      text: ' $unit',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: context.c.soft)),
              ]),
              style: T.number(22),
            ),
          ),
          if (failed)
            Text(context.s.tryAgain, style: T.small(context.c.errorText))
          else if (note != null)
            Text(note!, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small(context.c.soft)),
        ]),
      ),
    );
  }
}
