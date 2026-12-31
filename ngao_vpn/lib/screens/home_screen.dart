import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/data.dart';
import '../state/settings.dart';
import '../state/vpn.dart';
import '../widgets/beads.dart';
import '../widgets/common.dart';
import '../widgets/world_map.dart';
import 'settings_screen.dart';
import 'splash_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final vpn = ref.watch(vpnProvider);
    final premium = ref.watch(accountProvider)?.premium ?? false;
    final imported = ref.watch(settingsProvider.select((v) => v.useImported));
    final servers = ref.watch(serversProvider);
    final server = imported ? null : ref.watch(currentServerProvider);
    final tabs = ref.read(tabProvider.notifier);

    final error = switch (vpn.error) {
      null => vpn.phase == VpnPhase.offline ? s.noInternet : null,
      VpnError.permission => s.errPermission,
      VpnError.noReply => s.errNoReply,
      VpnError.stopped => s.errStopped,
      VpnError.revoked => s.errRevoked,
      VpnError.config => vpn.configAt == null ? s.errConfig : s.configAt(vpn.configAt!),
      VpnError.unsupported => s.errUnsupported,
      VpnError.refused => vpn.detail ?? s.genericError,
      VpnError.premiumEnded => s.errPremiumEnded,
      VpnError.limitReached => s.errLimitReached,
      VpnError.other => s.genericError,
    };
    final (status, sub, statusColor) = switch (vpn.phase) {
      VpnPhase.disconnected => (s.disconnected, s.tapOnce, c.ink),
      VpnPhase.connecting => (s.connecting, s.securing, c.goldText),
      VpnPhase.connected => (s.connected, clock(vpn.elapsed), c.accentText),
      VpnPhase.reconnecting => (s.reconnecting, vpn.waitingForNetwork ? s.waiting : s.paused, c.goldText),
      VpnPhase.offline => (s.offline, s.waiting, c.errorText),
    };
    final (used, unit) = bytes(vpn.rx + vpn.tx);

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
          child: Row(children: [
            const ShieldMark(),
            const SizedBox(width: 8),
            const Expanded(child: NgaoWordmark()),
            _PlanChip(premium: premium),
            IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: s.settings,
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (context) => const SettingsScreen())),
              icon: const Icon(Icons.tune_rounded),
            ),
          ]),
        ),
        _Stage(vpn: vpn, server: server, onTap: () {
          HapticFeedback.lightImpact();
          ref.read(vpnProvider.notifier).toggle();
        }),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Container(
              margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: NgaoColors.error, width: 1.5),
              ),
              child: Row(children: [
                Icon(vpn.phase == VpnPhase.offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
                    color: c.errorText),
                const SizedBox(width: 12),
                Expanded(child: Text(error, style: T.small())),
                if (vpn.upgrade && !premium) ...[
                  const SizedBox(width: 8),
                  NgaoTextButton(s.upgradeShort, color: c.goldText, onTap: () => tabs.go(TabNotifier.premium)),
                ],
              ]),
            ),
          ),
        Semantics(
          liveRegion: vpn.phase != VpnPhase.connected,
          child: Column(children: [
            Text(status, style: T.status(statusColor)),
            Text(sub,
                textAlign: TextAlign.center,
                style: T.body(c.soft).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(children: [
            NgaoCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                _Stat(Icons.arrow_downward_rounded, s.download, vpn.speed.down.toStringAsFixed(1), 'Mbps'),
                _Stat(Icons.arrow_upward_rounded, s.upload, vpn.speed.up.toStringAsFixed(1), 'Mbps'),
                _Stat(Icons.bar_chart_rounded, s.session, used, unit),
              ]),
            ),
            if (!imported) ...[
              const SizedBox(height: 10),
              DataTodayCard(premium: premium),
            ],
            const SizedBox(height: 10),
            _ServerCard(
              server: server,
              imported: imported,
              failed: servers.hasError && !servers.isLoading,
              onTap: () => tabs.go(TabNotifier.servers),
              onRetry: () => ref.invalidate(serversProvider),
            ),
            const SizedBox(height: 10),
            _QuickPick(servers: servers.value ?? const [], current: server?.id, premium: premium),
            if (!premium) ...[
              const SizedBox(height: 10),
              NgaoButton(s.upgrade, color: NgaoColors.gold, height: 46, onTap: () => tabs.go(TabNotifier.premium)),
            ],
          ]),
        ),
      ],
    );
  }
}

/// Today's data as the servers count it, against the free daily limit.
class DataTodayCard extends ConsumerWidget {
  const DataTodayCard({super.key, required this.premium});
  final bool premium;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final value = ref.watch(todayUsageProvider);
    final usage = value.value;
    final failed = value.hasError && !value.isLoading;
    final limit = premium ? null : usage?.dailyLimit;
    final reached = usage != null && limit != null && usage.today >= limit;
    String amount(int n) {
      final (v, unit) = bytes(n);
      return '$v $unit';
    }

    final String figure;
    if (usage != null) {
      figure = limit == null ? amount(usage.today) : s.ofLimit(amount(usage.today), amount(limit));
    } else {
      figure = failed ? '–' : '…';
    }
    final note = usage == null
        ? (failed ? (isOfflineValue(value) ? s.noInternet : s.genericError) : null)
        : reached
            ? s.limitReachedShort
            : limit == null
                ? s.noLimit
                : null;
    final share = limit == null || usage == null ? 0.0 : (usage.today / limit).clamp(0.0, 1.0);
    final bar = reached
        ? NgaoColors.error
        : share >= .8
            ? NgaoColors.gold
            : NgaoColors.emerald;
    return NgaoCard(
      onTap: failed ? () => ref.invalidate(dataUsageProvider) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Semantics(
        container: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.data_usage_rounded, size: 15, color: c.accentText),
            const SizedBox(width: 4),
            Expanded(
              child: Text(s.dataToday,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.soft)),
            ),
            if (AppConfig.demo) DemoChip(s.demoData),
          ]),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(figure, style: T.number(17)),
              ),
            ),
            if (note != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text(note,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: T.small(reached || failed ? c.errorText : c.soft)),
              ),
            ],
          ]),
          if (limit != null && usage != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: share, minHeight: 6, color: bar, backgroundColor: c.bg2),
            ),
          ],
        ]),
      ),
    );
  }
}

bool isOfflineValue(AsyncValue<Object?> value) => value.error != null && isOffline(value.error!);

class _PlanChip extends StatelessWidget {
  const _PlanChip({required this.premium});
  final bool premium;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: premium ? NgaoColors.gold : c.line, width: 1.5),
      ),
      child: Text(premium ? 'Premium' : context.s.free,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: premium ? c.goldText : c.soft)),
    );
  }
}

/// The map, the bead rings and the connect button, laid out in the design's
/// 390 by 350 drawing and scaled to the screen.
class _Stage extends StatelessWidget {
  const _Stage({required this.vpn, required this.server, required this.onTap});
  final VpnState vpn;
  final VpnServer? server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final on = vpn.phase == VpnPhase.connected;
    final working = vpn.phase == VpnPhase.connecting || vpn.phase == VpnPhase.reconnecting;
    final link = on
        ? NgaoColors.emerald
        : working
            ? NgaoColors.gold
            : c.soft;
    final (label, ink) = switch (vpn.phase) {
      VpnPhase.connected => (s.disconnect, NgaoColors.navy),
      VpnPhase.connecting || VpnPhase.reconnecting => (s.cancel, c.goldText),
      VpnPhase.offline => (s.tryAgain, c.soft),
      VpnPhase.disconnected => (s.connect, c.accentText),
    };
    final server = this.server;
    return LayoutBuilder(builder: (context, box) {
      final k = box.maxWidth / 390;
      return SizedBox(
        height: 350 * k,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(left: 0, right: 0, top: 0, height: 180 * k, child: WorldMap(color: c.dot)),
          if (server != null)
            Positioned.fill(
                child: ServerLink(lon: server.lon, lat: server.lat, color: link, end: const Offset(195, 142))),
          if (AppConfig.demo) Positioned(left: 20, top: 0, child: DemoChip(s.demoData)),
          Positioned(
            left: 65 * k,
            top: 86 * k,
            child: LiveRings(
              size: 260 * k,
              idle: c.line,
              mode: on
                  ? RingMode.on
                  : working
                      ? RingMode.working
                      : RingMode.idle,
              child: Semantics(
                button: true,
                label: label,
                excludeSemantics: true,
                onTap: onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 148 * k,
                  height: 148 * k,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? NgaoColors.emerald : c.card,
                    border: Border.all(color: on ? NgaoColors.emerald : c.line, width: 2),
                    boxShadow: [
                      BoxShadow(color: on ? NgaoColors.emerald.withAlpha(82) : c.shadow, blurRadius: on ? 44 : 28),
                    ],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onTap,
                      child: Center(
                        child: FittedBox(
                          child: SizedBox(
                            width: 124,
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              ShieldIcon(color: ink),
                              const SizedBox(height: 6),
                              Text(label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: label.length > 12 ? 14 : 16,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700,
                                      color: ink)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
    });
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.label, this.value, this.unit);
  final IconData icon;
  final String label, value, unit;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 15, color: c.accentText),
          const SizedBox(width: 4),
          Flexible(
              child: Text(label,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.soft))),
        ]),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(text: value, children: [
              TextSpan(
                  text: ' $unit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.soft)),
            ]),
            style: T.number(17),
          ),
        ),
      ]),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard(
      {required this.server, required this.imported, required this.failed, required this.onTap, required this.onRetry});
  final VpnServer? server;
  final bool imported, failed;
  final VoidCallback onTap, onRetry;

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final server = this.server;
    final title = imported
        ? s.importedConfig
        : server?.name(s.sw) ?? (failed ? s.tryAgain : '…');
    return NgaoCard(
      onTap: failed && !imported && server == null ? onRetry : onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        if (server != null)
          Flag(server.flag)
        else
          SizedBox.square(dimension: 38, child: Icon(imported ? Icons.key_rounded : Icons.public_rounded, color: c.soft)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: T.row()),
            if (server != null) Text(server.city, style: T.small(c.soft)),
          ]),
        ),
        if (server != null)
          Text(latencyText(server.ms), style: T.number(15, latencyColor(c, server.ms))),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, color: c.soft),
      ]),
    );
  }
}

class _QuickPick extends ConsumerWidget {
  const _QuickPick({required this.servers, required this.current, required this.premium});
  final List<VpnServer> servers;
  final String? current;
  final bool premium;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final picks = servers.where((v) => v.recommended && (premium || !v.premium)).take(3).toList();
    if (picks.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: s.quick,
      container: true,
      child: Row(children: [
        for (final (i, v) in picks.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                ref.read(settingsProvider.notifier).pickServer(v.id);
                if (v.id != current) ref.read(vpnProvider.notifier).reconnectIfOn();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: c.ink,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                side: BorderSide(color: v.id == current ? c.accentText : c.line, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(children: [
                  Flag(v.flag, size: 20),
                  const SizedBox(width: 7),
                  Text(v.name(s.sw),
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
