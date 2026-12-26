import 'package:material_ui/material_ui.dart';

class StudioColors {
  static const bg = Color(0xFF0B0F17);
  static const bgElevated = Color(0xFF101622);
  static const card = Color(0xFF141C2B);
  static const cardSoft = Color(0xFF1A2436);
  static const border = Color(0xFF243248);
  static const borderStrong = Color(0xFF334766);

  static const primary = Color(0xFF14B8A6); // Studio teal
  static const primaryDim = Color(0xFF0F766E);
  static const amber = Color(0xFFF59E0B); // Warm highlight / chapters
  static const sky = Color(0xFF38BDF8); // Screen recording accent
  static const rose = Color(0xFFEF4444); // Silence cut regions
  static const emerald = Color(0xFF22C55E); // Success / saved time

  static const textPrimary = Color(0xFFF1F5F9);
  static const textSecondary = Color(0xFF94A3B8);
  static const textMuted = Color(0xFF64748B);

  static const List<Color> accentPalette = [
    Color(0xFF14B8A6),
    Color(0xFF38BDF8),
    Color(0xFFF59E0B),
    Color(0xFFA78BFA),
    Color(0xFFF43F5E),
    Color(0xFF22C55E),
  ];

  static String colorToHex(Color c) {
    final r = (c.r * 255).round().clamp(0, 255).toInt().toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().clamp(0, 255).toInt().toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().clamp(0, 255).toInt().toRadixString(16).padLeft(2, '0');
    return '#${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
  }

  static Color hexToColor(String hex) {
    final cleaned = hex.replaceAll('#', '');
    if (cleaned.length == 6) {
      return Color(int.parse('FF$cleaned', radix: 16));
    }
    return primary;
  }
}

ThemeData buildStudioTheme() {
  final scheme = ColorScheme.dark(
    primary: StudioColors.primary,
    onPrimary: const Color(0xFF041413),
    secondary: StudioColors.amber,
    onSecondary: const Color(0xFF1A1002),
    surface: StudioColors.card,
    onSurface: StudioColors.textPrimary,
    error: StudioColors.rose,
    outline: StudioColors.border,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: StudioColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: StudioColors.bg,
      foregroundColor: StudioColors.textPrimary,
      elevation: 0,
      centerTitle: false,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: StudioColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: StudioColors.border, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: StudioColors.bgElevated,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: StudioColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: StudioColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: StudioColors.primary, width: 1.4),
      ),
      labelStyle: const TextStyle(color: StudioColors.textSecondary, fontSize: 13),
      hintStyle: const TextStyle(color: StudioColors.textMuted, fontSize: 13),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: StudioColors.primary,
      inactiveTrackColor: StudioColors.cardSoft,
      thumbColor: StudioColors.textPrimary,
      overlayColor: StudioColors.primary.withValues(alpha: 0.18),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? StudioColors.bg
              : StudioColors.textSecondary),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? StudioColors.primary
              : StudioColors.cardSoft),
      trackOutlineColor: WidgetStateProperty.all(StudioColors.border),
    ),
    dividerTheme: const DividerThemeData(
      color: StudioColors.border,
      thickness: 1,
      space: 1,
    ),
  );
}
