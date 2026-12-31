import 'package:flutter/material.dart';

/// Colour tokens from the NgaoVPN design. Read them with `context.c`.
@immutable
class NgaoColors extends ThemeExtension<NgaoColors> {
  const NgaoColors({
    required this.bg,
    required this.bg2,
    required this.card,
    required this.line,
    required this.dot,
    required this.ink,
    required this.soft,
    required this.accentText,
    required this.goldText,
    required this.errorText,
    required this.shadow,
  });

  static const navy = Color(0xFF0B1220);
  static const emerald = Color(0xFF00E5A0);
  static const gold = Color(0xFFFBBF24);
  static const error = Color(0xFFEF4444);

  final Color bg, bg2, card, line, dot, ink, soft;

  /// Darker in light mode, so small text stays readable.
  final Color accentText, goldText, errorText;
  final Color shadow;

  static const dark = NgaoColors(
    bg: navy,
    bg2: Color(0xFF111827),
    card: Color(0xFF162235),
    line: Color(0xFF293A54),
    dot: Color(0xFF24344D),
    ink: Color(0xFFFFFFFF),
    soft: Color(0xFF94A3B8),
    accentText: emerald,
    goldText: gold,
    errorText: Color(0xFFFF8A8A),
    shadow: Color(0x47000000),
  );

  static const light = NgaoColors(
    bg: Color(0xFFF3F6FA),
    bg2: Color(0xFFE6ECF3),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFCFD9E5),
    dot: Color(0xFFCBD6E3),
    ink: navy,
    soft: Color(0xFF526178),
    accentText: Color(0xFF00704C),
    goldText: Color(0xFF855600),
    errorText: Color(0xFFBE2626),
    shadow: Color(0x140B1220),
  );

  @override
  NgaoColors copyWith() => this;

  @override
  NgaoColors lerp(NgaoColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return NgaoColors(
      bg: mix(bg, other.bg),
      bg2: mix(bg2, other.bg2),
      card: mix(card, other.card),
      line: mix(line, other.line),
      dot: mix(dot, other.dot),
      ink: mix(ink, other.ink),
      soft: mix(soft, other.soft),
      accentText: mix(accentText, other.accentText),
      goldText: mix(goldText, other.goldText),
      errorText: mix(errorText, other.errorText),
      shadow: mix(shadow, other.shadow),
    );
  }
}

extension NgaoTheme on BuildContext {
  NgaoColors get c => Theme.of(this).extension<NgaoColors>()!;
}

/// Text styles from the design. Colour comes from the theme unless given.
class T {
  static const _tab = [FontFeature.tabularFigures()];

  static TextStyle title([Color? c]) =>
      TextStyle(fontSize: 30, height: 1.27, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: c);
  static TextStyle status([Color? c]) =>
      TextStyle(fontSize: 24, height: 1.25, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c);
  static TextStyle row([Color? c]) => TextStyle(fontSize: 16, height: 1.375, fontWeight: FontWeight.w700, color: c);
  static TextStyle body([Color? c]) => TextStyle(fontSize: 16, height: 1.5, color: c);
  static TextStyle small([Color? c]) => TextStyle(fontSize: 14, height: 1.43, color: c);
  static TextStyle section([Color? c]) =>
      TextStyle(fontSize: 15, height: 1.47, fontWeight: FontWeight.w700, color: c);
  static TextStyle number(double size, [Color? c]) =>
      TextStyle(fontSize: size, height: 1.3, fontWeight: FontWeight.w700, fontFeatures: _tab, color: c);
}

ThemeData ngaoTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? NgaoColors.dark : NgaoColors.light;
  final scheme = ColorScheme.fromSeed(seedColor: NgaoColors.emerald, brightness: brightness).copyWith(
    primary: NgaoColors.emerald,
    onPrimary: NgaoColors.navy,
    secondary: NgaoColors.gold,
    onSecondary: NgaoColors.navy,
    error: c.errorText,
    surface: c.bg,
    onSurface: c.ink,
    onSurfaceVariant: c.soft,
    outline: c.line,
  );
  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: 'Inter',
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    extensions: [c],
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: c.ink,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: TextStyle(color: c.soft),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      enabledBorder: border(c.line, 1.5),
      focusedBorder: border(NgaoColors.emerald, 2),
      errorBorder: border(NgaoColors.error, 2),
      focusedErrorBorder: border(NgaoColors.error, 2),
      errorMaxLines: 3,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 15, color: c.bg),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
