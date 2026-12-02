/// WMP format constants and version negotiation (spec §2). Pure Dart.
library;

const String kWmpFormat = 'wmp';
const String kWmpFormatVersion = '0.1.0';
const String kWmpMimetype = 'application/vnd.wanomaps.project+zip';
const String kWmpStorageCrs = 'EPSG:4326';

enum VersionCompat { same, newerMinor, unsupported }

/// Major must match; a newer minor is readable (unknown properties are ignored).
VersionCompat checkCompatible(String packageVersion, [String readerVersion = kWmpFormatVersion]) {
  final pkg = _parse(packageVersion);
  final own = _parse(readerVersion);
  if (pkg == null || own == null || pkg[0] != own[0]) return VersionCompat.unsupported;
  return pkg[1] > own[1] ? VersionCompat.newerMinor : VersionCompat.same;
}

List<int>? _parse(String v) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(v);
  if (m == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
}

/// Spec §1.4: relative POSIX path, no `..`, no drive letters, no backslashes (zip-slip guard).
bool isSafeEntryPath(Object? path) {
  if (path is! String || path.isEmpty || path.startsWith('/') || path.contains(r'\') || path.contains(':')) {
    return false;
  }
  return path.split('/').every((p) => p.isNotEmpty && p != '.' && p != '..');
}

/// GeoPackage table name of a layer: `l_` + uid without hyphens.
String tableNameFor(String layerUid) => 'l_${layerUid.replaceAll('-', '')}';
