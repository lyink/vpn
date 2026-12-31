import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/secrets.dart';
import '../vpn/vpn_engine.dart';
import 'data.dart';

/// Set in main() once the preferences have loaded.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

final secretsProvider = Provider<Secrets>((ref) => AppConfig.demo ? MemorySecrets() : DeviceSecrets());
final engineProvider = Provider<VpnEngine>((ref) => AppConfig.demo ? DemoEngine() : WireGuardEngine());
final repositoryProvider = Provider<Repository>((ref) => AppConfig.demo
    ? DemoRepository()
    : ApiRepository(AppConfig.apiBaseUrl, ref.watch(secretsProvider),
        onSessionEnded: () => ref.read(sessionEndedProvider.notifier).end()));

/// The time now. Tests replace it to step through minutes in an instant.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

@immutable
class AppSettings {
  const AppSettings({
    this.theme = ThemeMode.dark,
    this.lang = 'en',
    this.onboarded = false,
    this.serverId,
    this.autoServer = true,
    this.useImported = false,
    this.favourites = const {},
    this.customDns = const [],
    this.directApps = const {},
  });

  final ThemeMode theme;
  final String lang;
  final bool onboarded, autoServer, useImported;
  final String? serverId;
  final Set<String> favourites, directApps;
  final List<String> customDns;

  AppSettings copyWith({
    ThemeMode? theme,
    String? lang,
    bool? onboarded,
    bool? autoServer,
    bool? useImported,
    String? serverId,
    Set<String>? favourites,
    Set<String>? directApps,
    List<String>? customDns,
  }) =>
      AppSettings(
        theme: theme ?? this.theme,
        lang: lang ?? this.lang,
        onboarded: onboarded ?? this.onboarded,
        autoServer: autoServer ?? this.autoServer,
        useImported: useImported ?? this.useImported,
        serverId: serverId ?? this.serverId,
        favourites: favourites ?? this.favourites,
        directApps: directApps ?? this.directApps,
        customDns: customDns ?? this.customDns,
      );
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final p = ref.watch(prefsProvider);
    return AppSettings(
      theme: p.getString('theme') == 'light' ? ThemeMode.light : ThemeMode.dark,
      lang: p.getString('lang') ?? 'en',
      onboarded: p.getBool('onboarded') ?? false,
      serverId: p.getString('server'),
      autoServer: p.getBool('auto_server') ?? true,
      // The demo keeps its imported configuration in memory only.
      useImported: !AppConfig.demo && (p.getBool('use_imported') ?? false),
      favourites: (p.getStringList('favourites') ?? const []).toSet(),
      directApps: (p.getStringList('direct_apps') ?? const []).toSet(),
      customDns: p.getStringList('custom_dns') ?? const [],
    );
  }

  void _save(AppSettings next) {
    state = next;
    final p = ref.read(prefsProvider);
    p.setString('theme', next.theme == ThemeMode.light ? 'light' : 'dark');
    p.setString('lang', next.lang);
    p.setBool('onboarded', next.onboarded);
    p.setBool('auto_server', next.autoServer);
    p.setBool('use_imported', next.useImported);
    p.setStringList('favourites', next.favourites.toList());
    p.setStringList('direct_apps', next.directApps.toList());
    p.setStringList('custom_dns', next.customDns);
    final server = next.serverId;
    if (server != null) p.setString('server', server);
  }

  void setTheme(ThemeMode v) => _save(state.copyWith(theme: v));
  void setLang(String v) => _save(state.copyWith(lang: v));
  void finishOnboarding() => _save(state.copyWith(onboarded: true));
  void setAutoServer(bool v) => _save(state.copyWith(autoServer: v, useImported: false));
  void pickServer(String id) => _save(state.copyWith(serverId: id, autoServer: false, useImported: false));
  void setUseImported(bool v) => _save(state.copyWith(useImported: v));
  void setCustomDns(List<String> v) => _save(state.copyWith(customDns: v));

  static Set<String> _flip(Set<String> from, String id) =>
      from.contains(id) ? ({...from}..remove(id)) : {...from, id};
  void toggleFavourite(String id) => _save(state.copyWith(favourites: _flip(state.favourites, id)));
  void toggleDirectApp(String id) => _save(state.copyWith(directApps: _flip(state.directApps, id)));
}

/// Null until someone signs in or continues as a guest.
final accountProvider = NotifierProvider<AccountNotifier, Account?>(AccountNotifier.new);

class AccountNotifier extends Notifier<Account?> {
  @override
  Account? build() {
    final saved = ref.watch(prefsProvider).getString('account');
    if (saved == null) return null;
    if (!AppConfig.demo) Future.microtask(refresh);
    return Account.fromJson(jsonDecode(saved) as Map<String, dynamic>);
  }

  void set(Account account) {
    state = account;
    ref.read(prefsProvider).setString('account', jsonEncode(account.toJson()));
  }

  /// Picks up plan changes. A 401 ends the session through the repository.
  /// The demo has nothing to pick up, and its made-up Premium would be lost.
  Future<void> refresh() async {
    final api = ref.read(repositoryProvider);
    if (api is DemoRepository) return;
    // An account kept from the demo, or a token lost in a restore: sign in again.
    if (await ref.read(secretsProvider).read(Secrets.token) == null) {
      if (ref.mounted && state != null) clear();
      return;
    }
    try {
      final account = await api.me();
      if (ref.mounted && state != null) set(account);
    } catch (_) {
      // Offline or a server fault: keep what we have.
    }
  }

  void clear() {
    state = null;
    ref.read(prefsProvider).remove('account');
  }
}

final serversProvider = FutureProvider<List<VpnServer>>((ref) {
  // Signing in or upgrading can change the list.
  ref.watch(accountProvider.select((a) => (a?.contact, a?.premium)));
  return ref.watch(repositoryProvider).servers();
}, retry: (count, error) => null);

/// The server that Connect will use. Null while the list loads.
final currentServerProvider = Provider<VpnServer?>((ref) {
  final list = ref.watch(serversProvider).value ?? const <VpnServer>[];
  final settings = ref.watch(settingsProvider);
  final premium = ref.watch(accountProvider)?.premium ?? false;
  final open = list.where((s) => premium || !s.premium).toList();
  if (open.isEmpty) return null;
  if (!settings.autoServer) {
    for (final s in open) {
      if (s.id == settings.serverId) return s;
    }
  }
  return open.reduce((a, b) => (b.ms ?? 1 << 30) < (a.ms ?? 1 << 30) ? b : a);
});

/// Which bottom tab is showing.
final tabProvider = NotifierProvider<TabNotifier, int>(TabNotifier.new);

class TabNotifier extends Notifier<int> {
  static const home = 0, servers = 1, statistics = 2, premium = 3, profile = 4;
  @override
  int build() => home;
  void go(int tab) => state = tab;
}
