import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings.dart';
import '../data/google_auth.dart';
import '../core/theme.dart';
import '../state/settings.dart';
import '../state/vpn.dart';
import '../widgets/beads.dart';
import '../widgets/common.dart';
import 'devices_screen.dart';
import 'info_screen.dart';
import 'payments_screen.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _leave(WidgetRef ref, {required bool delete}) async {
    final vpn = ref.read(vpnProvider.notifier);
    final api = ref.read(repositoryProvider);
    final account = ref.read(accountProvider.notifier);
    final tabs = ref.read(tabProvider.notifier);
    final google = ref.read(googleAuthProvider);
    if (delete) {
      await api.deleteAccount();
    } else {
      try {
        await api.logout();
      } catch (_) {
        // Offline: still sign out on this phone.
      }
    }
    await vpn.disconnect();
    await google.signOut(); // So the next sign-in lets them choose an account
    tabs.go(TabNotifier.home);
    account.clear();
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.deleteAccount),
        content: Text(s.deleteWarn),
        actions: [
          NgaoTextButton(s.cancel, onTap: () => Navigator.pop(context, false)),
          NgaoTextButton(s.deleteAccount, color: context.c.errorText, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await _leave(ref, delete: true);
    } catch (_) {
      if (context.mounted) say(context, s.genericError);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final account = ref.watch(accountProvider);
    final settings = ref.watch(settingsProvider);
    final change = ref.read(settingsProvider.notifier);
    if (account == null) return const SizedBox.shrink();
    final guest = account.contact.isEmpty;
    final expires = account.expires;
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) => page));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Text(s.profile, style: T.title()),
        const SizedBox(height: 18),
        Row(children: [
          ExcludeSemantics(
            child: BeadRingBox(
              size: 72,
              count: 26,
              bead: 2,
              color: NgaoColors.emerald,
              child: CircleAvatar(
                radius: 27,
                backgroundColor: c.card,
                foregroundColor: c.ink,
                child: guest
                    ? const Icon(Icons.person_outline_rounded)
                    : Text(account.initials, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(guest ? s.guestName : account.name,
                  style: const TextStyle(fontSize: 20, height: 1.35, fontWeight: FontWeight.w700)),
              Text(guest ? s.guestSub : account.contact, style: T.section(c.soft).copyWith(fontWeight: FontWeight.w400)),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        NgaoCard(
          onTap: () => ref.read(tabProvider.notifier).go(TabNotifier.premium),
          child: Row(children: [
            const ShieldMark(width: 27),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(account.premium ? s.premiumPlan : s.freePlan, style: T.row()),
                if (!account.premium)
                  Text(s.upsell, style: T.small(c.soft))
                else if (expires != null)
                  Text(s.expires(s.date(expires)), style: T.small(c.soft)),
              ]),
            ),
            const SizedBox(width: 8),
            Text(account.premium ? s.manage : s.upgradeShort,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.goldText)),
          ]),
        ),
        SectionTitle(s.account, top: 20),
        LinkRow(s.devices, onTap: () => open(const DevicesScreen())),
        LinkRow(s.payments, onTap: () => open(const PaymentsScreen())),
        SectionTitle(s.preferences),
        const SizedBox(height: 8),
        Text(s.language, style: T.row().copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Segmented<String>(
            items: const {'en': 'English', 'sw': 'Kiswahili'}, value: settings.lang, onChanged: change.setLang),
        const SizedBox(height: 16),
        Text(s.appearance, style: T.row().copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Segmented<ThemeMode>(
            items: {ThemeMode.dark: s.dark, ThemeMode.light: s.light},
            value: settings.theme,
            onChanged: change.setTheme),
        SectionTitle(s.helpLegal),
        LinkRow(s.help, onTap: () => open(InfoScreen(slug: 'help', title: s.help))),
        LinkRow(s.privacy, onTap: () => open(InfoScreen(slug: 'privacy', title: s.privacy))),
        LinkRow(s.terms, onTap: () => open(InfoScreen(slug: 'terms', title: s.terms))),
        const SizedBox(height: 22),
        NgaoOutlineButton(s.logout, onTap: () => _leave(ref, delete: false)),
        if (!guest) ...[
          const SizedBox(height: 6),
          NgaoTextButton(s.deleteAccount, color: c.errorText, onTap: () => _confirmDelete(context, ref)),
        ],
      ],
    );
  }
}
