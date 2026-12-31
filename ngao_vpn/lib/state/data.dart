import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/secrets.dart';
import 'settings.dart';
import 'vpn.dart';

/// Riverpod retries failed providers by default. Here a failure shows its own
/// state with a Try again button instead.
Duration? noRetry(int count, Object error) => null;

/// Plans on sale. Needs no sign-in.
final plansProvider = FutureProvider<List<Plan>>((ref) => ref.watch(repositoryProvider).plans(), retry: noRetry);

final devicesProvider =
    FutureProvider.autoDispose<List<Device>>((ref) => ref.watch(repositoryProvider).devices(), retry: noRetry);

final paymentsProvider =
    FutureProvider.autoDispose<List<Payment>>((ref) => ref.watch(repositoryProvider).payments(), retry: noRetry);

final pageProvider = FutureProvider.autoDispose
    .family<InfoPage, String>((ref, slug) => ref.watch(repositoryProvider).page(slug), retry: noRetry);

/// What the servers counted today, and this phone's own count when it was
/// fetched. The servers report every few seconds, so between fetches the
/// app adds what this phone has used since.
typedef UsageSnapshot = ({DataUsage usage, int localBase});

final dataUsageProvider = AsyncNotifierProvider<DataUsageNotifier, UsageSnapshot>(DataUsageNotifier.new, retry: noRetry);

class DataUsageNotifier extends AsyncNotifier<UsageSnapshot> {
  int get _local => UsageNotifier.today(ref.read(usageProvider));

  @override
  Future<UsageSnapshot> build() async {
    // Signing in, out or upgrading changes the answer.
    ref.watch(accountProvider.select((a) => (a?.contact, a?.premium)));
    final usage = await ref.watch(repositoryProvider).usage();
    return (usage: usage, localBase: _local);
  }

  /// Stores an answer fetched elsewhere, such as during a connection check.
  void put(DataUsage usage) => state = AsyncData((usage: usage, localBase: _local));

  /// Fetches again and returns the servers' figure. Throws when it can't.
  Future<DataUsage> fetch() async {
    final usage = await ref.read(repositoryProvider).usage();
    if (ref.mounted) put(usage);
    return usage;
  }
}

/// Today's data as shown: the servers' figure plus what this phone has used
/// since it was fetched.
final todayUsageProvider = Provider<AsyncValue<DataUsage>>((ref) {
  final snap = ref.watch(dataUsageProvider);
  final local = UsageNotifier.today(ref.watch(usageProvider));
  return snap.whenData((s) => s.usage.plus(local - s.localBase));
});

/// True after the backend ended the session, until the sign-in screen has
/// said so.
final sessionEndedProvider = NotifierProvider<SessionNotifier, bool>(SessionNotifier.new);

class SessionNotifier extends Notifier<bool> {
  bool _ending = false;

  @override
  bool build() => false;

  /// Any 401: disconnect, forget the token and go back to sign-in.
  Future<void> end() async {
    if (_ending || ref.read(accountProvider) == null) return;
    _ending = true;
    try {
      await ref.read(vpnProvider.notifier).disconnect();
      await ref.read(secretsProvider).delete(Secrets.token);
      ref.read(tabProvider.notifier).go(TabNotifier.home);
      ref.read(accountProvider.notifier).clear();
      state = true;
    } finally {
      _ending = false;
    }
  }

  void seen() => state = false;
}

/// Brings the account, today's data and the server list up to date when the
/// app comes back to the screen, at most once a minute.
final refresherProvider = NotifierProvider<Refresher, DateTime?>(Refresher.new);

class Refresher extends Notifier<DateTime?> {
  static const every = Duration(minutes: 1);

  @override
  DateTime? build() => null;

  /// Returns false when it was too soon to refresh again.
  bool refresh() {
    final now = ref.read(clockProvider)();
    final last = state;
    if (last != null && now.difference(last) < every) return false;
    state = now;
    if (ref.read(accountProvider) == null) return true;
    ref.read(accountProvider.notifier).refresh();
    ref.invalidate(dataUsageProvider);
    ref.invalidate(serversProvider);
    return true;
  }
}
