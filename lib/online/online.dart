/// Online services: place search (Nominatim) and routing (Valhalla). Both need internet; the app
/// says so in the UI and never pretends to work offline.
///
/// * Nominatim (OpenStreetMap Foundation): usage policy — max 1 request/s, identify the app with a
///   User-Agent, no autocomplete. We only send a query when the user presses Search.
/// * Valhalla on the FOSSGIS server (valhalla1.openstreetmap.de): free public demo service with a
///   fair-use limit; meant for light use. A self-hosted Valhalla/GraphHopper URL can replace it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../app/app_info.dart';

const kNominatimUrl = 'https://nominatim.openstreetmap.org/search';
const kNominatimReverseUrl = 'https://nominatim.openstreetmap.org/reverse';
const kValhallaUrl = 'https://valhalla1.openstreetmap.de/route';

class OnlineException implements Exception {
  OnlineException(this.message);
  final String message;
  @override
  String toString() => message;
}

final _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 10)
  ..userAgent = kUserAgent;

Future<Object?> _json(Future<HttpClientRequest> open, {Object? body}) async {
  try {
    final req = await open;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 25));
    // a weak signal can stall in the middle of the answer: never wait forever
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 25));
    if (res.statusCode == 429) throw OnlineException('The service is busy (rate limit). Try again in a minute.');
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 400) {
      final msg = data is Map ? (data['error'] ?? data['error_message'] ?? '') : '';
      throw OnlineException('Service error ${res.statusCode}${msg == '' ? '' : ': $msg'}');
    }
    return data;
  } on SocketException {
    throw OnlineException('No internet connection.');
  } on HandshakeException {
    throw OnlineException('Secure connection failed.');
  } on HttpException {
    throw OnlineException('The connection broke off. Try again.');
  } on TimeoutException {
    throw OnlineException('The service did not answer in time.');
  } on FormatException {
    throw OnlineException('Unexpected answer from the service.');
  }
}

/// True when the tile server answers at all (any HTTP status) — hint for the online/offline badge.
Future<bool> hostReachable(String host) async {
  try {
    final req = await _client.headUrl(Uri.https(host, '/')).timeout(const Duration(seconds: 8));
    final res = await req.close().timeout(const Duration(seconds: 8));
    await res.drain<void>();
    return true;
  } catch (_) {
    return false;
  }
}

// ---------------------------------------------------------------- geocoding

class Place {
  const Place(this.name, this.detail, this.lon, this.lat, this.bounds);
  final String name, detail;
  final double lon, lat;
  final List<double>? bounds; // w s e n
}

DateTime _lastNominatim = DateTime.fromMillisecondsSinceEpoch(0);

Future<List<Place>> searchPlaces(String query, {List<double>? near}) async {
  // policy: at most one request per second
  final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_lastNominatim);
  if (wait > Duration.zero) await Future<void>.delayed(wait);
  _lastNominatim = DateTime.now();
  final uri = Uri.parse(kNominatimUrl).replace(queryParameters: {
    'q': query,
    'format': 'jsonv2',
    'limit': '10',
    if (near != null) 'viewbox': '${near[0] - 1},${near[1] + 1},${near[0] + 1},${near[1] - 1}',
  });
  final data = await _json(_client.getUrl(uri));
  return [
    for (final r in (data as List? ?? const []))
      if (r is Map)
        Place(
          '${r['name'] ?? ''}'.isEmpty ? '${r['display_name']}'.split(',').first : '${r['name']}',
          '${r['display_name'] ?? ''}',
          double.parse('${r['lon']}'),
          double.parse('${r['lat']}'),
          r['boundingbox'] is List && (r['boundingbox'] as List).length == 4
              ? () {
                  final b = [for (final v in r['boundingbox'] as List) double.parse('$v')]; // s n w e
                  return [b[2], b[0], b[3], b[1]];
                }()
              : null,
        ),
  ];
}

final _placeCache = <String, String?>{};

/// Place name for a photo stamp: village, district, regency/city, province (most local first),
/// in [lang]. Null when offline or nothing is known — never a guess. Cached per ~100 m.
Future<String?> placeName(double lon, double lat, {String lang = 'en'}) async {
  final key = '${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)},$lang';
  if (_placeCache.containsKey(key)) return _placeCache[key];
  final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_lastNominatim);
  if (wait > Duration.zero) await Future<void>.delayed(wait);
  _lastNominatim = DateTime.now();
  try {
    final uri = Uri.parse(kNominatimReverseUrl).replace(queryParameters: {
      'lat': lat.toStringAsFixed(6),
      'lon': lon.toStringAsFixed(6),
      'format': 'jsonv2',
      'zoom': '14',
      'addressdetails': '1',
      'accept-language': lang,
    });
    final data = await _json(_client.getUrl(uri)).timeout(const Duration(seconds: 8));
    final name = data is Map && data['address'] is Map ? formatPlace(data['address'] as Map) : null;
    _placeCache[key] = name;
    return name;
  } on Object {
    return null; // offline, slow or refused: leave the line out
  }
}

/// "Village, district, regency, province" from a Nominatim address (duplicates dropped).
String? formatPlace(Map address) {
  String? pick(List<String> keys) {
    for (final k in keys) {
      final v = '${address[k] ?? ''}'.trim();
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  final parts = <String>[];
  for (final v in [
    pick(['village', 'suburb', 'neighbourhood', 'hamlet', 'quarter', 'town']),
    pick(['city_district', 'municipality', 'district', 'subdistrict']),
    pick(['county', 'city', 'regency']),
    pick(['state', 'province', 'region']),
  ]) {
    if (v != null && !parts.contains(v)) parts.add(v);
  }
  if (parts.isEmpty) {
    final country = pick(['country']);
    return country;
  }
  return parts.join(', ');
}

// ---------------------------------------------------------------- routing

enum TravelMode { walking, driving }

class RouteStep {
  const RouteStep(this.instruction, this.meters, this.seconds, this.type, [this.shapeIndex = 0]);
  final String instruction;
  final int shapeIndex; // where on the route line the manoeuvre is (vertex index)
  final double meters, seconds;
  final int type; // Valhalla maneuver type (for the icon)
}

class RouteResult {
  const RouteResult(this.mode, this.coordinates, this.meters, this.seconds, this.steps);
  final TravelMode mode;
  final List<List<double>> coordinates; // [lon, lat]
  final double meters, seconds;
  final List<RouteStep> steps;
}

Future<RouteResult> fetchRoute(List<double> from, List<double> to, TravelMode mode) async {
  final data = await _json(_client.postUrl(Uri.parse(kValhallaUrl)), body: {
    'locations': [
      {'lat': from[1], 'lon': from[0]},
      {'lat': to[1], 'lon': to[0]},
    ],
    'costing': mode == TravelMode.walking ? 'pedestrian' : 'auto',
    'directions_options': {'units': 'kilometers', 'language': 'en-US'},
  });
  final trip = (data as Map?)?['trip'] as Map?;
  if (trip == null) throw OnlineException('No route found.');
  final coords = <List<double>>[];
  final steps = <RouteStep>[];
  for (final leg in (trip['legs'] as List? ?? const [])) {
    final legShape = decodePolyline6('${(leg as Map)['shape']}');
    coords.addAll(legShape);
    final decodedLeg = legShape.length;
    for (final m in (leg['maneuvers'] as List? ?? const [])) {
      final mm = m as Map;
      steps.add(RouteStep('${mm['instruction']}', ((mm['length'] as num?) ?? 0) * 1000, ((mm['time'] as num?) ?? 0).toDouble(),
          (mm['type'] as num?)?.toInt() ?? 0, coords.length - decodedLeg + ((mm['begin_shape_index'] as num?)?.toInt() ?? 0)));
    }
  }
  final sum = trip['summary'] as Map? ?? const {};
  return RouteResult(mode, coords, ((sum['length'] as num?) ?? 0) * 1000, ((sum['time'] as num?) ?? 0).toDouble(), steps);
}

/// Google encoded polyline with 6-digit precision (Valhalla) → [[lon, lat], …].
List<List<double>> decodePolyline6(String s) {
  final out = <List<double>>[];
  var i = 0, lat = 0, lon = 0;
  int next() {
    var result = 0, shift = 0, b = 0;
    do {
      b = s.codeUnitAt(i++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20 && i < s.length);
    return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
  }

  while (i < s.length) {
    lat += next();
    if (i >= s.length) break;
    lon += next();
    out.add([lon / 1e6, lat / 1e6]);
  }
  return out;
}
