import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/data.dart';
import '../widgets/states.dart';

/// Privacy policy, terms or help, written by staff in the panel under Pages.
class InfoScreen extends ConsumerWidget {
  const InfoScreen({super.key, required this.slug, required this.title});

  /// privacy, terms or help.
  final String slug;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s, c = context.c;
    final page = ref.watch(pageProvider(slug));
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(pageProvider(slug).future).then((_) {}, onError: (_) {}),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          AsyncBody<InfoPage>(
            value: page,
            onRetry: () => ref.invalidate(pageProvider(slug)),
            describe: (e) => e is ApiException && e.status == 404 ? s.pageMissing : null,
            isEmpty: (p) => p.body(s.sw).trim().isEmpty,
            empty: StateMessage(icon: Icons.info_outline_rounded, text: s.pageMissing),
            data: (p) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, block) in pageBlocks(p.body(s.sw)).indexed)
                Padding(
                  padding: EdgeInsets.only(top: block.heading && i > 0 ? 20 : 0, bottom: block.heading ? 4 : 12),
                  child: block.heading
                      ? Semantics(header: true, child: Text(block.text, style: T.row(c.ink)))
                      : Text(block.text, style: T.body()),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
