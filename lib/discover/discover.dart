import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One ready-made map in Discover: an A3 georeferenced PDF shipped with the app.
class DiscoverMap {
  DiscoverMap(this.json);
  final Map<String, dynamic> json;

  String get id => '${json['id']}';
  String get title => '${json['title']}';
  String get region => '${json['region'] ?? ''}';
  String get kind => '${json['kind'] ?? 'Map'}';
  String get paper => '${json['paper'] ?? 'A3'}';
  String get source => '${json['source'] ?? ''}';
  String get file => 'assets/discover/${json['file']}';
  String? get thumb => json['thumb'] == null ? null : 'assets/discover/${json['thumb']}';
  List<double> get bbox => [for (final v in json['bbox'] as List) (v as num).toDouble()]; // w, s, e, n
  List<double> get center => [(bbox[0] + bbox[2]) / 2, (bbox[1] + bbox[3]) / 2];

  bool contains(double lon, double lat) => lon >= bbox[0] && lon <= bbox[2] && lat >= bbox[1] && lat <= bbox[3];

  /// Words searched: title, region, kind.
  bool matches(String q) {
    final t = '$title $region $kind'.toLowerCase();
    return q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(t.contains);
  }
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
