import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/i18n.dart';

/// Where Discover PDFs are hosted (public Supabase Storage bucket; reading needs no key).
const kDiscoverBase = '${String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://zbvnywrvxkrvkwdqfubt.supabase.co')}/storage/v1/object/public/discover';

/// One ready-made map in Discover: an A3 georeferenced PDF. The catalogue and thumbnails ship with the app;
/// the PDF is downloaded on request so the app stays small however many maps there are.
class DiscoverMap {
  DiscoverMap(this.json);
  final Map<String, dynamic> json;

  String get id => '${json['id']}';
  /// Title as printed on the map (Indonesian); also names the downloaded file, so it never changes with language.
  String get printedTitle => '${json['title']}';
  String get title => appLanguage == 'id' ? printedTitle : _englishTitle;
  String get region => '${json['region'] ?? ''}';
  String get kind => '${json['kind'] ?? 'Map'}'; // catalogue value, compared in code
  String get kindLabel => appLanguage == 'id' ? kind : (const {'Administrasi': 'Administrative', 'Batas desa': 'Village boundaries'}[kind] ?? kind);
  String get paper => '${json['paper'] ?? 'A3'}';
  String get source => appLanguage == 'id' ? '${json['source'] ?? ''}' : '${json['source'] ?? ''}'.replaceAll('Desember', 'December');

  // shortcut: built from the id prefix (kab-, kota-, kaltim-provinsi) and the region; add an 'title_en' field when other kinds come.
  String get _englishTitle {
    final name = region.split(',').first.trim();
    final area = id == 'kaltim-provinsi' ? 'East Kalimantan Province' : id.startsWith('kota-') ? '$name City' : '$name Regency';
    return kind == 'Batas desa' ? 'Village boundaries of $area' : 'Administrative map of $area';
  }
  String get fileName => '${json['file']}';
  String get url => '$kDiscoverBase/$fileName';
  int get size => (json['size'] as num?)?.toInt() ?? 0; // bytes
  int? get scale => (json['scale'] as num?)?.toInt();
  String? get thumb => json['thumb'] == null ? null : 'assets/discover/${json['thumb']}';
  List<double> get bbox => [for (final v in json['bbox'] as List) (v as num).toDouble()]; // w, s, e, n
  List<double> get center => [(bbox[0] + bbox[2]) / 2, (bbox[1] + bbox[3]) / 2];

  /// Inside the mapped area: its outline when the catalogue has one, else the map frame.
  bool contains(double lon, double lat) {
    final rings = json['area'] as List?;
    if (rings == null) return lon >= bbox[0] && lon <= bbox[2] && lat >= bbox[1] && lat <= bbox[3];
    return rings.any((r) => _inRing(r as List, lon, lat));
  }

  /// Words searched: title, region, kind.
  bool matches(String q) {
    final t = '$printedTitle $_englishTitle $region $kind $kindLabel'.toLowerCase();
    return q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(t.contains);
  }
}

/// Even-odd ray casting; ring is [[lon, lat], ...].
bool _inRing(List ring, double x, double y) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i] as List, b = ring[j] as List;
    final ax = (a[0] as num).toDouble(), ay = (a[1] as num).toDouble(), bx = (b[0] as num).toDouble(), by = (b[1] as num).toDouble();
    if ((ay > y) != (by > y) && x < (bx - ax) * (y - ay) / (by - ay) + ax) inside = !inside;
  }
  return inside;
}

/// Maps for where the user stands first: those covering the position (smallest area first, so the
/// town map comes before the province map), then the rest by distance to their centre.
List<DiscoverMap> nearestFirst(List<DiscoverMap> maps, double? lon, double? lat) {
  if (lon == null || lat == null) return maps;
  double area(DiscoverMap m) => (m.bbox[2] - m.bbox[0]) * (m.bbox[3] - m.bbox[1]);
  double dist(DiscoverMap m) {
    final c = m.center, k = math.cos(lat * math.pi / 180);
    return math.sqrt(math.pow((c[0] - lon) * k, 2) + math.pow(c[1] - lat, 2));
  }

  final inside = maps.where((m) => m.contains(lon, lat)).toList()..sort((a, b) => area(a).compareTo(area(b)));
  final other = maps.where((m) => !m.contains(lon, lat)).toList()..sort((a, b) => dist(a).compareTo(dist(b)));
  return [...inside, ...other];
}

final discoverProvider = FutureProvider<List<DiscoverMap>>((ref) async {
  final j = jsonDecode(await rootBundle.loadString('assets/discover/catalog.json')) as Map<String, dynamic>;
  return [for (final m in j['maps'] as List) DiscoverMap((m as Map).cast<String, dynamic>())];
});
