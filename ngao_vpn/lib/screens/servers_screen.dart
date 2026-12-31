import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/settings.dart';
import '../state/vpn.dart';
import '../widgets/common.dart';

enum _Filter { all, free, premium, favourites }

class ServersScreen extends ConsumerStatefulWidget {
  const ServersScreen({super.key});
  @override
  ConsumerState<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends ConsumerState<ServersScreen> {
  String _query = '';
  _Filter _filter = _Filter.all;

  void _choose(VpnServer? server) {
    final premium = ref.read(accountProvider)?.premium ?? false;
    final tabs = ref.read(tabProvider.notifier);
    if (server != null && server.premium && !premium) {
      tabs.go(TabNotifier.premium);
      return;
    }
    HapticFeedback.selectionClick();
    final settings = ref.read(settingsProvider.notifier);
    final before = ref.read(settingsProvider).useImported ? null : ref.read(currentServerProvider)?.id;
    server == null ? settings.setAutoServer(true) : settings.pickServer(server.id);
    if (ref.read(currentServerProvider)?.id != before) ref.read(vpnProvider.notifier).reconnectIfOn();
    tabs.go(TabNotifier.home);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final settings = ref.watch(settingsProvider);
    final servers = ref.watch(serversProvider);
    final auto = settings.autoServer && !settings.useImported;
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(serversProvider);
        try {
          await ref.read(serversProvider.future);
        } catch (_) {
          // The list below shows the problem.
        }
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Text(s.selectServer, style: T.title()),
          const SizedBox(height: 16),
          TextField(
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: s.searchServers,
              prefixIcon: Icon(Icons.search_rounded, color: c.soft),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c.card)),
            ),
          ),
          const SizedBox(height: 12),
          NgaoCard(
            onTap: () => _choose(null),
            border: auto ? NgaoColors.emerald : null,
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: NgaoColors.emerald, borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.bolt_rounded, color: NgaoColors.navy),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.fastest, style: T.row()),
                  Text(s.fastestSub, style: T.small(c.soft)),
                ]),
              ),
              if (auto) Icon(Icons.check_rounded, color: c.accentText),
            ]),
          ),
          const SizedBox(height: 14),
          Segmented<_Filter>(
            items: {
              _Filter.all: s.all,
              _Filter.free: s.free,
              _Filter.premium: 'Premium',
              _Filter.favourites: s.favourites,
            },
            value: _filter,
            onChanged: (v) => setState(() => _filter = v),
          ),
          ...servers.when(
            skipLoadingOnRefresh: true,
            loading: () => const [SizedBox(height: 18), _Skeleton()],
            error: (error, stack) => [
              const SizedBox(height: 32),
              Text(s.noInternet, textAlign: TextAlign.center, style: T.body(c.soft)),
              const SizedBox(height: 16),
              NgaoButton(s.tryAgain, onTap: () => ref.invalidate(serversProvider)),
            ],
            data: (all) => _list(s, c, settings, all),
          ),
        ],
      ),
    );
  }

  List<Widget> _list(S s, NgaoColors c, AppSettings settings, List<VpnServer> all) {
    final list = all.where((v) {
      final text = '${v.nameEn} ${v.nameSw} ${v.city}'.toLowerCase();
      return text.contains(_query) &&
          switch (_filter) {
            _Filter.all => true,
            _Filter.free => !v.premium,
            _Filter.premium => v.premium,
            _Filter.favourites => settings.favourites.contains(v.id),
          };
    }).toList();
    if (list.isEmpty) {
      return [
        Padding(
            padding: const EdgeInsets.only(top: 28),
            child: Text(s.noMatch, textAlign: TextAlign.center, style: T.body(c.soft))),
      ];
    }
    final plain = _filter == _Filter.all && _query.isEmpty;
    final groups = plain
        ? {
            s.recommended: list.where((v) => v.recommended).toList(),
            s.others: list.where((v) => !v.recommended).toList(),
          }
        : {'${s.results}: ${list.length}': list};
    return [
      for (final g in groups.entries)
        if (g.value.isNotEmpty) ...[
          SectionTitle(g.key, top: 20),
          for (final v in g.value) _ServerRow(server: v, onTap: () => _choose(v)),
        ],
    ];
  }
}

class _ServerRow extends ConsumerWidget {
  const _ServerRow({required this.server, required this.onTap});
  final VpnServer server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final settings = ref.watch(settingsProvider);
    final chosen = !settings.useImported && ref.watch(currentServerProvider)?.id == server.id;
    final locked = server.premium && !(ref.watch(accountProvider)?.premium ?? false);
    final fav = settings.favourites.contains(server.id);
    final name = server.name(s.sw);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: Row(children: [
        Expanded(
          child: Semantics(
            selected: chosen,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: chosen ? NgaoColors.emerald : Colors.transparent, width: 2.5),
                    ),
                    child: Flag(server.flag, size: 36),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(name, style: T.row())),
                        if (locked)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(Icons.lock_outline_rounded,
                                size: 17, color: c.goldText, semanticLabel: s.premiumOnly),
                          ),
                      ]),
                      Text(server.city, style: T.small(c.soft)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(latencyText(server.ms), style: T.number(15, latencyColor(c, server.ms))),
                    const SizedBox(height: 4),
                    _Load(server.load),
                  ]),
                ]),
              ),
            ),
          ),
        ),
        IconButton(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          tooltip: s.favourite(name),
          isSelected: fav,
          onPressed: () => ref.read(settingsProvider.notifier).toggleFavourite(server.id),
          icon: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded, color: fav ? NgaoColors.gold : c.soft),
        ),
      ]),
    );
  }
}

/// Server load as five beads.
class _Load extends StatelessWidget {
  const _Load(this.percent);
  final int percent;

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.s.load(percent),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++)
            Container(
              width: 6.4,
              height: 6.4,
              margin: const EdgeInsets.only(left: 2.6),
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: i < (percent / 20).ceil() ? context.c.soft : context.c.line),
            ),
        ]),
      );
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();
  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300), lowerBound: .45, value: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _fade.stop() : _fade.repeat(reverse: true);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget bar(double w, double h) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(8)));
    return ExcludeSemantics(
      child: FadeTransition(
        opacity: _fade,
        child: Column(children: [
          for (final w in [140.0, 108.0, 158.0, 124.0, 148.0, 100.0])
            Container(
              height: 70,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
              child: Row(children: [
                Container(width: 38, height: 38, decoration: BoxDecoration(color: c.card, shape: BoxShape.circle)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [bar(w, 14), const SizedBox(height: 8), bar(80, 12)],
                  ),
                ),
                bar(52, 14),
              ]),
            ),
        ]),
      ),
    );
  }
}
