/// WMP colours are `#RRGGBB` or `#RRGGBBAA` (alpha LAST). Flutter/MapLibre want ARGB / rgba().
library;

/// Returns a 32-bit ARGB integer, or null for malformed input.
int? parseWmpColor(Object? value) {
  if (value is! String) return null;
  final m = RegExp(r'^#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$').firstMatch(value);
  if (m == null) return null;
  final rgb = int.parse(m.group(1)!, radix: 16);
  final alpha = m.group(2) == null ? 0xFF : int.parse(m.group(2)!, radix: 16);
  return (alpha << 24) | rgb;
}

/// CSS `rgba(r,g,b,a)` string for MapLibre style JSON.
String? wmpColorToRgba(Object? value, {double opacity = 1.0}) {
  final argb = parseWmpColor(value);
  if (argb == null) return null;
  final a = ((argb >> 24) & 0xFF) / 255.0 * opacity.clamp(0.0, 1.0);
  return 'rgba(${(argb >> 16) & 0xFF},${(argb >> 8) & 0xFF},${argb & 0xFF},${_trim(a)})';
}

String _trim(double v) {
  final s = v.toStringAsFixed(3);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}
