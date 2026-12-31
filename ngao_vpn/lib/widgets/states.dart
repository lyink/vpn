import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import 'common.dart';

/// The sentence to show for a failed call.
String errorText(S s, Object error) {
  if (isOffline(error)) return s.noInternet;
  if (error is ApiException && error.message != null && error.message!.isNotEmpty) return error.message!;
  return s.genericError;
}

/// A centred message for a screen with nothing else to show: loading, empty,
/// offline or failed.
class StateMessage extends StatelessWidget {
  const StateMessage({super.key, required this.icon, required this.text, this.onRetry});
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 40, color: c.soft),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: T.body(c.soft)),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            NgaoButton(context.s.tryAgain, onTap: onRetry),
          ],
        ]),
      ),
    );
  }
}

class LoadingMessage extends StatelessWidget {
  const LoadingMessage({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
}

/// Shows [data] once [value] has loaded, and the loading, offline or error
/// message until then. [empty] is shown when [isEmpty] says there is nothing.
class AsyncBody<V> extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.value,
    required this.onRetry,
    required this.data,
    this.isEmpty,
    this.empty,
    this.describe,
  });

  final AsyncValue<V> value;
  final VoidCallback onRetry;
  final Widget Function(V data) data;
  final bool Function(V data)? isEmpty;
  final Widget? empty;

  /// Replaces the usual error sentence, such as for a 404.
  final String? Function(Object error)? describe;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    // A refresh that fails keeps showing what was there.
    if (value.hasValue && !value.hasError) {
      final v = value.requireValue;
      if (isEmpty != null && isEmpty!(v) && empty != null) return empty!;
      return data(v);
    }
    if (value.hasError && !value.isLoading) {
      final error = value.error!;
      final own = describe?.call(error);
      if (own != null) return StateMessage(icon: Icons.info_outline_rounded, text: own);
      return StateMessage(
        icon: isOffline(error) ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
        text: errorText(s, error),
        onRetry: onRetry,
      );
    }
    return const LoadingMessage();
  }
}
