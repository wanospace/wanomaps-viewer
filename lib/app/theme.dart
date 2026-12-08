
import 'package:flutter/material.dart';

/// WanoMaps design system "Field Precision" (docs/phase4/design_system_proposal.md): neutral
/// surfaces, one teal accent shared with WanoMaps Builder, hairline borders instead of shadows, a fixed
/// type and spacing scale. The map is the content; chrome stays quiet. Both themes are first-class.
const kBrandTeal = Color(0xFF173D2B); // Forest Green (name kept: used across the app)

/// WanoMaps palette: Forest Green, Palm Green, Sage, Ivory, Harvest Gold.
const kForest = Color(0xFF173D2B), kPalm = Color(0xFF527A45), kSage = Color(0xFFA5B69A), kIvory = Color(0xFFF3F1E8), kHarvest = Color(0xFFC6A45A);

/// Radii (keep panels small, not bubbly).
abstract final class Tok {
  static const r = 10.0; // panels, cards, map controls
  static const rSmall = 6.0; // chips, tags, inputs
  static const rSheet = 16.0; // top of bottom sheets
  static const gap = 8.0;
}

/// Spacing scale: 4 · 8 · 12 · 16 · 24 · 32. New code uses only these values.
abstract final class Space {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0;
}

/// Semantic colour roles and analytic colours. Read with `WanoColors.of(context)`.
/// Analytic colours keep one meaning each (fire, water, vegetation…) and are never decoration.
@immutable
class WanoColors extends ThemeExtension<WanoColors> {
  const WanoColors({
    required this.bg,
    required this.bg2,
    required this.surface,
    required this.elevated,
    required this.text,
    required this.text2,
    required this.muted,
    required this.border,
    required this.accent,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.fire,
    required this.water,
    required this.vegetation,
    required this.caution,
    required this.terrain,
    required this.neutral,
  });

  final Color bg, bg2, surface, elevated, text, text2, muted, border, accent, success, warning, danger, info;
  final Color fire, water, vegetation, caution, terrain, neutral;

  static WanoColors of(BuildContext context) => Theme.of(context).extension<WanoColors>()!;

  static const light = WanoColors(
    bg: kIvory,
    bg2: Color(0xFFECE9DD),
    surface: Color(0xFFFFFDF8),
    elevated: Color(0xFFFFFFFF),
    text: Color(0xFF17201B),
    text2: Color(0xFF3F4A43),
    muted: Color(0xFF6B746D),
    border: Color(0xFFE1DED1),
    accent: kBrandTeal,
    success: Color(0xFF2F9E44),
    warning: Color(0xFFD9480F),
    danger: Color(0xFFC92A2A),
    info: Color(0xFF1C7ED6),
    fire: Color(0xFFE8590C),
    water: Color(0xFF1971C2),
    vegetation: Color(0xFF2B8A3E),
    caution: Color(0xFFF08C00),
    terrain: Color(0xFF8D6E63),
    neutral: Color(0xFF6B7280),
  );

  static const dark = WanoColors(
    bg: Color(0xFF0D1410),
    bg2: Color(0xFF121B16),
    surface: Color(0xFF16201A),
    elevated: Color(0xFF1C2820),
    text: Color(0xFFECEBE3),
    text2: Color(0xFFBDC4BA),
    muted: Color(0xFF8E978C),
    border: Color(0xFF2A362E),
    accent: kSage,
    success: Color(0xFF5FCF75),
    warning: Color(0xFFFFA94D),
    danger: Color(0xFFFF6B6B),
    info: Color(0xFF4DABF7),
    fire: Color(0xFFFF8A4C),
    water: Color(0xFF4DABF7),
    vegetation: Color(0xFF69DB7C),
    caution: Color(0xFFFFC078),
    terrain: Color(0xFFBCAAA4),
    neutral: Color(0xFF9CA3AF),
  );

  @override
  WanoColors copyWith() => this;

  @override
  WanoColors lerp(ThemeExtension<WanoColors>? other, double t) => t < 0.5 ? this : (other as WanoColors? ?? this);
}

/// Colours of the data kinds (observation, forecast, modelled, historical): what kind of evidence a
/// value is. Read with `Theme.of(context).extension<DataColors>()!`.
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

  static final light = DataColors(
    observation: const Color(0xFFD9480F), // measured / detected
    forecast: const Color(0xFF1C7ED6),
    model: const Color(0xFF7048E8), // modelled risk, susceptibility
    historical: const Color(0xFF495057),
    warning: WanoColors.light.warning,
    ok: WanoColors.light.success,
    border: WanoColors.light.border,
    mutedText: WanoColors.light.muted,
  );

  static final dark = DataColors(
    observation: const Color(0xFFFF8A4C),
    forecast: const Color(0xFF4DABF7),
    model: const Color(0xFF9775FA),
    historical: const Color(0xFFADB5BD),
    warning: WanoColors.dark.warning,
    ok: WanoColors.dark.success,
    border: WanoColors.dark.border,
    mutedText: WanoColors.dark.muted,
  );

  @override
  DataColors copyWith() => this;

  @override
  DataColors lerp(ThemeExtension<DataColors>? other, double t) => t < 0.5 ? this : (other as DataColors? ?? this);
}

/// Numbers that line up (statistics, coordinates).
const kTabular = [FontFeature.tabularFigures()];

/// Type scale: display, page title, section title, section label, body, secondary, caption.
TextTheme _textTheme(WanoColors c) => TextTheme(
      displaySmall: TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.4, color: c.text, height: 1.15),
      headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3, color: c.text),
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: c.text), // page title
      titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text), // section title
      titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text),
      bodyLarge: TextStyle(fontSize: 15, height: 1.4, color: c.text),
      bodyMedium: TextStyle(fontSize: 14, height: 1.4, color: c.text),
      bodySmall: TextStyle(fontSize: 13, height: 1.35, color: c.text2), // secondary
      labelLarge: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.text2),
      labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: c.muted), // section label
    );

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final c = dark ? WanoColors.dark : WanoColors.light;
  final data = dark ? DataColors.dark : DataColors.light;
  final base = ColorScheme.fromSeed(seedColor: kBrandTeal, brightness: brightness);
  // Neutral surfaces (the seed would tint every surface teal).
  final scheme = base.copyWith(
    primary: c.accent,
    onPrimary: dark ? kForest : kIvory,
    primaryContainer: c.accent.withValues(alpha: dark ? 0.22 : 0.12),
    onPrimaryContainer: dark ? c.accent : kForest,
    secondaryContainer: c.accent.withValues(alpha: dark ? 0.22 : 0.12),
    onSecondaryContainer: dark ? c.accent : kForest,
    error: c.danger,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.muted,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: dark ? const Color(0xFF19241D) : const Color(0xFFF8F6EE),
    surfaceContainer: c.bg2,
    surfaceContainerHigh: dark ? const Color(0xFF22262B) : const Color(0xFFEAEDF0),
    surfaceContainerHighest: dark ? const Color(0xFF292E34) : const Color(0xFFE3E6EA),
    outline: dark ? const Color(0xFF3A4048) : const Color(0xFFCDD2D8),
    outlineVariant: c.border,
  );
  final text = _textTheme(c);
  final border = BorderSide(color: c.border);
  RoundedRectangleBorder rr(double r, {BorderSide side = BorderSide.none}) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: side);
  const minTarget = Size(44, 44); // field use: gloves, sun
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.surface,
    visualDensity: VisualDensity.standard,
    extensions: [c, data],
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: c.text2, size: 22),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: c.surface,
      margin: const EdgeInsets.symmetric(vertical: Space.xs),
      shape: rr(Tok.r, side: border),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
      iconColor: c.text2,
      titleTextStyle: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: text.bodySmall?.copyWith(color: c.muted),
      minVerticalPadding: Space.s,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      indicatorShape: rr(Tok.r),
      height: 64,
      elevation: 0,
      iconTheme: WidgetStateProperty.resolveWith((s) =>
          IconThemeData(size: 22, color: s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : c.muted)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 11.5,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? c.text : c.muted)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      dragHandleColor: c.border,
      dragHandleSize: const Size(36, 4),
      backgroundColor: c.surface,
      modalBackgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: dark ? 0.5 : 0.32),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Tok.rSheet))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.elevated,
      surfaceTintColor: Colors.transparent,
      shape: rr(Tok.r + 4, side: dark ? border : BorderSide.none),
      titleTextStyle: text.titleLarge,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.elevated,
      surfaceTintColor: Colors.transparent,
      shape: rr(Tok.r, side: border),
      elevation: 3,
      textStyle: text.bodyMedium,
    ),
    menuTheme: MenuThemeData(
        style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(c.elevated),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            shape: WidgetStatePropertyAll(rr(Tok.r, side: border)))),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: rr(Tok.r),
      backgroundColor: dark ? const Color(0xFFE7E9EC) : const Color(0xFF1F2328),
      contentTextStyle: TextStyle(fontSize: 14, color: dark ? const Color(0xFF14171A) : Colors.white),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: dark ? const Color(0xFFE7E9EC) : const Color(0xFF1F2328), borderRadius: BorderRadius.circular(Tok.rSmall)),
      textStyle: TextStyle(fontSize: 12, color: dark ? const Color(0xFF14171A) : Colors.white),
    ),
    chipTheme: ChipThemeData(
      side: border,
      shape: rr(Tok.rSmall),
      backgroundColor: c.surface,
      selectedColor: scheme.primaryContainer,
      checkmarkColor: scheme.onPrimaryContainer,
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.text),
      secondaryLabelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
      padding: const EdgeInsets.symmetric(horizontal: Space.s),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: minTarget, shape: rr(8), textStyle: text.labelLarge, elevation: 0)),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(minimumSize: minTarget, shape: rr(8), elevation: 0, backgroundColor: c.surface)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: minTarget, foregroundColor: c.text, side: BorderSide(color: scheme.outline), shape: rr(8), textStyle: text.labelLarge)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: minTarget, shape: rr(8), textStyle: text.labelLarge)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: minTarget, foregroundColor: c.text2)),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(rr(8)),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
        textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primaryContainer : c.surface),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : c.text2),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.transparent : scheme.outline),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      inactiveTrackColor: c.border,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.border, circularTrackColor: Colors.transparent),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.bg2,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
      hintStyle: TextStyle(color: c.muted, fontSize: 14),
      labelStyle: TextStyle(color: c.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.accent, width: 1.5)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.text,
      foregroundColor: c.surface,
      elevation: 2,
      highlightElevation: 3,
      extendedTextStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      shape: rr(Tok.r + 4),
    ),
    expansionTileTheme: ExpansionTileThemeData(shape: const Border(), collapsedShape: const Border(), iconColor: c.muted, collapsedIconColor: c.muted),
  );
}
