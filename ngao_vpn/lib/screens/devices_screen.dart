import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/data.dart';
import '../state/settings.dart';
import '../widgets/common.dart';
import '../widgets/states.dart';

/// Phones that have connected with this account. GET and DELETE /devices/
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});
  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  int? _removing;

  Future<void> _remove(Device device) async {
    final s = context.s;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.removeTitle),
        content: Text(s.removeWarn),
        actions: [
          NgaoTextButton(s.cancel, onTap: () => Navigator.pop(context, false)),
          NgaoTextButton(s.remove, color: context.c.errorText, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _removing = device.id);
    try {
      await ref.read(repositoryProvider).removeDevice(device.id);
      if (!mounted) return;
      say(context, s.removed);
      ref.invalidate(devicesProvider);
    } catch (e) {
      if (mounted) say(context, errorText(s, e));
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final devices = ref.watch(devicesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.devices)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(devicesProvider.future).then((_) {}, onError: (_) {}),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          Row(children: [
            Expanded(child: Text(s.devicesNote, style: T.small(c.soft))),
            if (AppConfig.demo) ...[const SizedBox(width: 8), DemoChip(s.demoData)],
          ]),
          const SizedBox(height: 12),
          AsyncBody<List<Device>>(
            value: devices,
            onRetry: () => ref.invalidate(devicesProvider),
            isEmpty: (list) => list.isEmpty,
            empty: StateMessage(icon: Icons.smartphone_rounded, text: s.noDevices),
            data: (list) {
              // This phone first, then the most recently used.
              final sorted = [...list]..sort((a, b) =>
                  a.thisPhone != b.thisPhone ? (a.thisPhone ? -1 : 1) : b.lastUsed.compareTo(a.lastUsed));
              var n = 0;
              return Column(children: [
                for (final d in sorted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: NgaoCard(
                      border: d.thisPhone ? NgaoColors.emerald : null,
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      child: Row(children: [
                        Icon(Icons.smartphone_rounded, color: d.thisPhone ? c.accentText : c.soft),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(d.thisPhone ? s.thisPhone : s.phoneNumbered(++n), style: T.row()),
                            Text(s.lastUsed(s.date(d.lastUsed)), style: T.small(c.soft)),
                            Text(s.added(s.date(d.added)), style: T.small(c.soft)),
                            if (d.thisPhone) Text(s.thisPhoneNote, style: T.small(c.soft)),
                          ]),
                        ),
                        if (!d.thisPhone)
                          _removing == d.id
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                                )
                              : NgaoTextButton(s.remove,
                                  color: c.errorText, onTap: _removing == null ? () => _remove(d) : null),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
        ]),
      ),
    );
  }
}
