import 'package:flutter/material.dart';

/// WanoMaps brand: deep teal, matching WanoMaps Builder. Restrained, map-centric, readable outdoors.
const kBrandTeal = Color(0xFF0F766E);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: kBrandTeal, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    visualDensity: VisualDensity.standard,
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, foregroundColor: scheme.onSurface, elevation: 0),
    navigationBarTheme: NavigationBarThemeData(indicatorColor: scheme.primaryContainer),
    bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 3,
      shape: const CircleBorder(),
    ),
  );
}
