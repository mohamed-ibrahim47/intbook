import 'package:flutter/material.dart';

/// The one accent colour (design §5.8): crimson, lighter on black so it stays readable.
const accentDark = Color(0xFFF0435E);
const accentLight = Color(0xFFC8243C);

/// Black and white like the E3 icon; the accent only marks progress, "next" and primary actions.
ThemeData intbookTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
  final fg = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
  final accent = dark ? accentDark : accentLight;
  final muted = dark ? const Color(0xFF9A9AA2) : const Color(0xFF5F5F66);
  final card = dark ? const Color(0xFF111114) : const Color(0xFFF4F4F6);
  final line = dark ? const Color(0xFF26262B) : const Color(0xFFE3E3E8);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: accent,
    onPrimary: const Color(0xFFFFFFFF),
    secondary: fg,
    onSecondary: bg,
    // Amber, not red: a red error would look like the crimson accent.
    error: dark ? const Color(0xFFFFB547) : const Color(0xFFB45309),
    onError: dark ? const Color(0xFF1A1206) : const Color(0xFFFFFFFF),
    surface: bg,
    onSurface: fg,
    onSurfaceVariant: muted,
    surfaceContainerLowest: bg,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: card,
    surfaceContainerHighest: line,
    outline: muted,
    outlineVariant: line,
  );
  return ThemeData(
    useMaterial3: true,
    splashFactory: InkRipple.splashFactory,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    dividerColor: line,
    appBarTheme: AppBarTheme(backgroundColor: bg, foregroundColor: fg, elevation: 0, scrolledUnderElevation: 0, centerTitle: false),
    cardTheme: CardThemeData(color: card, elevation: 0, margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg,
      indicatorColor: accent.withValues(alpha: 0.18),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? accent : muted)),
      labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: s.contains(WidgetState.selected) ? accent : muted)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: accent, linearTrackColor: line),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? const Color(0xFFFFFFFF) : muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? accent : line),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: accent, foregroundColor: const Color(0xFFFFFFFF)),
  );
}
