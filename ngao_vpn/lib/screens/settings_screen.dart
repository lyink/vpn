import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/secrets.dart';
import '../state/settings.dart';
import '../state/vpn.dart';
import '../widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final config = ref.read(vpnProvider.notifier).lastConfig;
    if (config == null) return say(context, s.exportNone);
    final copy = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.exportWarnTitle),
        content: Text(s.exportWarn),
        actions: [
          NgaoTextButton(s.cancel, onTap: () => Navigator.pop(context, false)),
          NgaoTextButton(s.copy, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (copy != true) return;
    await Clipboard.setData(ClipboardData(text: config));
    if (context.mounted) say(context, s.copied);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final settings = ref.watch(settingsProvider);
    final change = ref.read(settingsProvider.notifier);
    final android = defaultTargetPlatform == TargetPlatform.android;
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) => page));

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          SectionTitle(s.vpnProtocol, top: 8),
          LinkRow('WireGuard', note: s.wireguardNote),
          SectionTitle(s.protection),
          if (android)
            LinkRow(s.killSwitch,
                note: s.killSwitchNote, onTap: () => ref.read(engineProvider).openSystemVpnSettings()),
          SwitchRow(s.dnsLeak, note: s.dnsLeakNote, value: true),
          SectionTitle(s.automatic),
          SwitchRow(s.autoServer, note: s.autoServerNote, value: settings.autoServer, onChanged: (v) {
            final now = ref.read(currentServerProvider);
            // Turning it off keeps whichever server is in use.
            v || now == null ? change.setAutoServer(v) : change.pickServer(now.id);
          }),
          SwitchRow(s.publicWifi, note: s.notYet, value: false),
          SwitchRow(s.startup, note: s.notYet, value: false),
          SectionTitle(s.advanced),
          if (android)
            LinkRow(s.split,
                value: settings.directApps.isEmpty ? s.off : s.apps(settings.directApps.length),
                onTap: () => open(const SplitScreen())),
          LinkRow(s.customDns,
              value: settings.customDns.isEmpty ? s.off : settings.customDns.first,
              onTap: () => open(const DnsScreen())),
          LinkRow(s.importConfig,
              value: settings.useImported ? s.on : null, onTap: () => open(const ImportScreen())),
          LinkRow(s.exportConfig, onTap: () => _export(context, ref)),
          LinkRow(s.logs, onTap: () => open(const LogsScreen())),
          const SizedBox(height: 16),
          Text(s.nextConnection, style: T.small(c.soft)),
        ],
      ),
    );
  }
}

class SplitScreen extends ConsumerStatefulWidget {
  const SplitScreen({super.key});
  @override
  ConsumerState<SplitScreen> createState() => _SplitScreenState();
}

class _SplitScreenState extends ConsumerState<SplitScreen> {
  late final Future<List<InstalledApp>> _apps = ref.read(engineProvider).apps();

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final direct = ref.watch(settingsProvider.select((v) => v.directApps));
    return Scaffold(
      appBar: AppBar(title: Text(s.split)),
      body: FutureBuilder<List<InstalledApp>>(
        future: _apps,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(s.genericError, style: T.body(c.soft)));
          final apps = snap.data;
          if (apps == null) return const Center(child: CircularProgressIndicator());
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            itemCount: apps.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                    padding: const EdgeInsets.only(bottom: 8), child: Text(s.splitNote, style: T.body(c.soft)));
              }
              final app = apps[i - 1];
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
                child: Row(children: [
                  Expanded(child: Text(app.name, style: T.row())),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 176,
                    child: Segmented<bool>(
                      items: {false: s.covered, true: s.direct},
                      value: direct.contains(app.id),
                      onChanged: (_) => ref.read(settingsProvider.notifier).toggleDirectApp(app.id),
                    ),
                  ),
                ]),
              );
            },
          );
        },
      ),
    );
  }
}

class DnsScreen extends ConsumerStatefulWidget {
  const DnsScreen({super.key});
  @override
  ConsumerState<DnsScreen> createState() => _DnsScreenState();
}

class _DnsScreenState extends ConsumerState<DnsScreen> {
  late final _text = TextEditingController(text: ref.read(settingsProvider).customDns.join(', '));
  bool _bad = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final dns = parseDns(_text.text);
    if (dns == null) return setState(() => _bad = true);
    ref.read(settingsProvider.notifier).setCustomDns(dns);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(s.customDns)),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Text(s.dnsHint, style: T.body(context.c.soft)),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autocorrect: false,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(hintText: '1.1.1.1, 9.9.9.9', errorText: _bad ? s.dnsBad : null),
        ),
        const SizedBox(height: 20),
        NgaoButton(s.save, onTap: _save),
      ]),
    );
  }
}

class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});
  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  final _text = TextEditingController();

  /// Null while the text looks fine, otherwise what to fix.
  String? _bad;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.s;
    final text = _text.text.trim();
    if (!looksLikeWireGuard(text)) return setState(() => _bad = s.importBad);
    // The WireGuard library has the last word, so a configuration that
    // can't connect is refused here, with the line to fix.
    String? at;
    try {
      at = await ref.read(engineProvider).validate(text);
    } on MissingPluginException {
      at = null; // No tunnel on this device; the check at connect time still runs
    }
    if (!mounted) return;
    if (at != null) return setState(() => _bad = s.configAt(at!));
    await ref.read(secretsProvider).write(Secrets.imported, text);
    if (!mounted) return;
    ref.read(settingsProvider.notifier).setUseImported(true);
    Navigator.pop(context);
  }

  Future<void> _remove() async {
    await ref.read(secretsProvider).delete(Secrets.imported);
    if (!mounted) return;
    ref.read(settingsProvider.notifier).setUseImported(false);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final inUse = ref.watch(settingsProvider.select((v) => v.useImported));
    return Scaffold(
      appBar: AppBar(title: Text(s.importConfig)),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Text(s.importNote, style: T.body(context.c.soft)),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autocorrect: false,
          enableSuggestions: false,
          minLines: 10,
          maxLines: 16,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
          decoration: InputDecoration(hintText: s.importHint, errorText: _bad),
        ),
        const SizedBox(height: 20),
        NgaoButton(s.useThis, onTap: _save),
        if (inUse) NgaoTextButton(s.removeImport, onTap: _remove),
      ]),
    );
  }
}

class LogsScreen extends ConsumerWidget {
  const LogsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final logs = ref.watch(logProvider);
    String name(String event) => switch (event) {
          'connecting' => s.connecting,
          'connected' => s.connected,
          'reconnecting' => s.reconnecting,
          'disconnected' => s.disconnected,
          'switching' => s.switching,
          _ => s.genericError,
        };
    return Scaffold(
      appBar: AppBar(title: Text(s.logs), actions: [
        if (logs.isNotEmpty) NgaoTextButton(s.clear, onTap: ref.read(logProvider.notifier).clear),
        const SizedBox(width: 12),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Text(s.logsNote, style: T.body(context.c.soft)),
        const SizedBox(height: 8),
        if (logs.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 24), child: Text(s.logsEmpty, style: T.body())),
        for (final e in logs)
          LinkRow(name(e.event),
              note: e.server.isEmpty ? null : e.server,
              value: '${two(e.time.hour)}:${two(e.time.minute)}:${two(e.time.second)}'),
      ]),
    );
  }
}
