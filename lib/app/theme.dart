import 'package:flutter/material.dart';

/// WanoMaps design system — "Precision & Technical": neutral charcoal/grey surfaces, one restrained
/// teal accent (shared with WanoMaps Builder), thin borders instead of heavy shadows, compact radii.
/// The map is the content; chrome stays quiet. Both themes are first-class.
const kBrandTeal = Color(0xFF0F766E);

/// Radii and spacing used across panels (keep cards small, not bubbly).
abstract final class Tok {
  static const r = 10.0; // panels, cards, sheets content
  static const rSmall = 6.0; // chips, tags, inputs
  static const gap = 8.0;
}

/// Semantic colours that must stay distinguishable in light and dark theme (map overlays, data
/// status). Read with `Theme.of(context).extension<DataColors>()!`.
@immutable
class DataColors extends ThemeExtension<DataColors> {
  const DataColors({
    required this.observation,
    required this.forecast,
    required this.model,
    required this.historical,
    required this.warning,
    required this.ok,
    required this.border,
    required this.mutedText,
  });

  final Color observation, forecast, model, historical, warning, ok, border, mutedText;

  static const light = DataColors(
    observation: Color(0xFFD9480F), // measured / detected
    forecast: Color(0xFF1C7ED6),
    model: Color(0xFF7048E8), // modelled risk, susceptibility
    historical: Color(0xFF495057),
    warning: Color(0xFFE8590C),
    ok: Color(0xFF2F9E44),
    border: Color(0xFFE3E5E8),
    mutedText: Color(0xFF6B7280),
  );

  static const dark = DataColors(
    observation: Color(0xFFFF8A4C),
    forecast: Color(0xFF4DABF7),
    model: Color(0xFF9775FA),
    historical: Color(0xFFADB5BD),
    warning: Color(0xFFFFA94D),
    ok: Color(0xFF69DB7C),
    border: Color(0xFF2C3036),
    mutedText: Color(0xFF9CA3AF),
  );

  @override
  DataColors copyWith() => this;

  @override
  DataColors lerp(ThemeExtension<DataColors>? other, double t) => t < 0.5 ? this : (other as DataColors? ?? this);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final data = dark ? DataColors.dark : DataColors.light;
  final base = ColorScheme.fromSeed(seedColor: kBrandTeal, brightness: brightness);
  // Neutral surfaces (the seed would tint every surface teal): charcoal in dark, white/grey in light.
  final scheme = base.copyWith(
    primary: dark ? const Color(0xFF5EC9BC) : kBrandTeal,
    surface: dark ? const Color(0xFF16181B) : Colors.white,
    onSurface: dark ? const Color(0xFFE6E8EB) : const Color(0xFF15171A),
    onSurfaceVariant: data.mutedText,
    surfaceContainerLowest: dark ? const Color(0xFF111316) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF1A1D20) : const Color(0xFFF8F9FA),
    surfaceContainer: dark ? const Color(0xFF1E2125) : const Color(0xFFF3F4F6),
    surfaceContainerHigh: dark ? const Color(0xFF23272B) : const Color(0xFFEDEFF2),
    surfaceContainerHighest: dark ? const Color(0xFF2A2E33) : const Color(0xFFE6E8EB),
    outline: dark ? const Color(0xFF3A3F45) : const Color(0xFFCDD1D6),
    outlineVariant: data.border,
  );
  final border = BorderSide(color: data.border);
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tok.r));
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF111316) : const Color(0xFFF8F9FA),
    visualDensity: VisualDensity.standard,
    extensions: [data],
    dividerTheme: DividerThemeData(color: data.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF111316) : const Color(0xFFF8F9FA),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tok.r), side: border),
    ),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primary.withValues(alpha: dark ? 0.22 : 0.12),
      height: 64,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurface)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
    ),
    dialogTheme: DialogThemeData(backgroundColor: scheme.surface, shape: rounded),
    chipTheme: ChipThemeData(
      side: border,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tok.rSmall)),
      labelStyle: const TextStyle(fontSize: 12.5),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(side: BorderSide(color: scheme.outline), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)))),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))))),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.outline)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 2,
      shape: const CircleBorder(),
    ),
  );
}
