import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// The main action on a screen.
class NgaoButton extends StatelessWidget {
  const NgaoButton(this.label, {super.key, required this.onTap, this.color = NgaoColors.emerald, this.busy = false, this.height = 54});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final bool busy;
  final double height;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: NgaoColors.navy,
          disabledBackgroundColor: context.c.bg2,
          disabledForegroundColor: context.c.soft,
          minimumSize: Size.fromHeight(height),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700),
        ),
        child: busy
            ? SizedBox.square(
                dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: context.c.accentText))
            : Text(label, textAlign: TextAlign.center),
      );
}

class NgaoOutlineButton extends StatelessWidget {
  const NgaoOutlineButton(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: context.c.ink,
          side: BorderSide(color: context.c.line, width: 1.5),
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );
}

class NgaoTextButton extends StatelessWidget {
  const NgaoTextButton(this.label, {super.key, required this.onTap, this.color});
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: color ?? context.c.accentText,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );
}

class NgaoCard extends StatelessWidget {
  const NgaoCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16), this.border});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [BoxShadow(color: context.c.shadow, blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Material(
        color: context.c.card,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: border == null ? BorderSide.none : BorderSide(color: border!, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// A row of choices where one is always picked.
class Segmented<V> extends StatelessWidget {
  const Segmented({super.key, required this.items, required this.value, required this.onChanged});
  final Map<V, String> items;
  final V value;
  final ValueChanged<V> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.bg2, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        for (final e in items.entries)
          Expanded(
            child: Semantics(
              button: true,
              selected: e.key == value,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (e.key == value) return;
                  HapticFeedback.selectionClick();
                  onChanged(e.key);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: e.key == value ? c.card : c.card.withAlpha(0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(e.value,
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600, color: e.key == value ? c.ink : c.soft)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.top = 24});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 2),
        child: Semantics(header: true, child: Text(text, style: T.section(context.c.soft))),
      );
}

/// A settings row that opens something.
class LinkRow extends StatelessWidget {
  const LinkRow(this.name, {super.key, this.note, this.value, this.onTap});
  final String name;
  final String? note, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: T.row().copyWith(fontWeight: FontWeight.w600)),
              if (note != null) Text(note!, style: T.small(c.soft)),
            ]),
          ),
          if (value != null) ...[
            const SizedBox(width: 12),
            Flexible(child: Text(value!, textAlign: TextAlign.end, style: T.small(c.soft))),
          ],
          if (onTap != null) Icon(Icons.chevron_right_rounded, color: c.soft),
        ]),
      ),
    );
  }
}

/// A settings row with a switch. A null [onChanged] greys it out.
class SwitchRow extends StatelessWidget {
  const SwitchRow(this.name, {super.key, required this.note, required this.value, this.onChanged});
  final String name, note;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final locked = onChanged == null;
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 66),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: T.row(locked && !value ? c.soft : c.ink).copyWith(fontWeight: FontWeight.w600)),
              Text(note, style: T.small(c.soft)),
            ]),
          ),
          const SizedBox(width: 12),
          Switch(
            value: value,
            onChanged: onChanged == null
                ? null
                : (v) {
                    HapticFeedback.selectionClick();
                    onChanged!(v);
                  },
            thumbColor: WidgetStatePropertyAll(value ? NgaoColors.navy : Colors.white),
            trackColor: WidgetStatePropertyAll(value ? NgaoColors.emerald : c.line),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
        ]),
      ),
    );
  }
}

class Flag extends StatelessWidget {
  const Flag(this.code, {super.key, this.size = 38});
  final String code;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
        child: Image.asset(
          'assets/flags/$code.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (context, error, stack) => Container(
            width: size,
            height: size,
            color: context.c.bg2,
            alignment: Alignment.center,
            child: Text(code.toUpperCase(), style: TextStyle(fontSize: size * .34, fontWeight: FontWeight.w700)),
          ),
        ),
      );
}

/// Marks figures that are made up.
class DemoChip extends StatelessWidget {
  const DemoChip(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: context.c.bg2, borderRadius: BorderRadius.circular(13)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.c.soft)),
      );
}

/// Green under 100 ms, amber under 200, red above.
Color latencyColor(NgaoColors c, int? ms) => ms == null
    ? c.soft
    : ms < 100
        ? c.accentText
        : ms < 200
            ? c.goldText
            : c.errorText;

String latencyText(int? ms) => ms == null ? '–' : '$ms ms';

void say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
