/// UTM ↔ WGS 84 (transverse Mercator, Krüger series to n³ — sub-millimetre inside a zone). Pure Dart.
///
/// Plantation and survey data in Indonesia is usually in UTM (e.g. EPSG:32650 = zone 50 N), so field
/// users often have coordinates like "50N 542624 82178" rather than degrees.
library;

import 'dart:math' as math;

const _a = 6378137.0;
const _f = 1 / 298.257223563;
const _k0 = 0.9996;
final double _n = _f / (2 - _f);
final double _bigA = _a / (1 + _n) * (1 + _n * _n / 4 + math.pow(_n, 4) / 64);
final List<double> _alpha = [
  _n / 2 - 2 * _n * _n / 3 + 5 * math.pow(_n, 3) / 16,
  13 * _n * _n / 48 - 3 * math.pow(_n, 3) / 5,
  61 * math.pow(_n, 3) / 240,
];
final List<double> _beta = [
  _n / 2 - 2 * _n * _n / 3 + 37 * math.pow(_n, 3) / 96,
  _n * _n / 48 + math.pow(_n, 3) / 15,
  17 * math.pow(_n, 3) / 480,
];
final List<double> _delta = [
  2 * _n - 2 * _n * _n / 3 - 2 * math.pow(_n, 3),
  7 * _n * _n / 3 - 8 * math.pow(_n, 3) / 5,
  56 * math.pow(_n, 3) / 15,
];

double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
double _cosh(double x) => (math.exp(x) + math.exp(-x)) / 2;
double _atanh(double x) => 0.5 * math.log((1 + x) / (1 - x));

class Utm {
  const Utm(this.zone, this.north, this.easting, this.northing);
  final int zone;
  final bool north;
  final double easting, northing;

  /// "50N 542624 82178" (metres rounded).
  String format() => '$zone${north ? 'N' : 'S'} ${easting.round()} ${northing.round()}';
}

/// Standard UTM zone of a longitude (Norway/Svalbard exceptions are irrelevant here).
int utmZone(double lon) => (((lon + 180) / 6).floor() % 60) + 1;

Utm lonLatToUtm(double lon, double lat, {int? zone}) {
  final z = zone ?? utmZone(lon);
  final lam = (lon - (z * 6 - 183)) * math.pi / 180;
  final phi = lat * math.pi / 180;
  final c = 2 * math.sqrt(_n) / (1 + _n);
  final t = _sinh(_atanh(math.sin(phi)) - c * _atanh(c * math.sin(phi)));
  final xi = math.atan2(t, math.cos(lam));
  final eta = _atanh(math.sin(lam) / math.sqrt(1 + t * t));
  var e = eta, nn = xi;
  for (var j = 1; j <= 3; j++) {
    e += _alpha[j - 1] * math.cos(2 * j * xi) * _sinh(2 * j * eta);
    nn += _alpha[j - 1] * math.sin(2 * j * xi) * _cosh(2 * j * eta);
  }
  final north = lat >= 0;
  return Utm(z, north, 500000 + _k0 * _bigA * e, (north ? 0 : 10000000) + _k0 * _bigA * nn);
}

/// Returns `[lon, lat]`.
List<double> utmToLonLat(int zone, bool north, double easting, double northing) {
  final xi = (northing - (north ? 0 : 10000000)) / (_k0 * _bigA);
  final eta = (easting - 500000) / (_k0 * _bigA);
  var xp = xi, ep = eta;
  for (var j = 1; j <= 3; j++) {
    xp -= _beta[j - 1] * math.sin(2 * j * xi) * _cosh(2 * j * eta);
    ep -= _beta[j - 1] * math.cos(2 * j * xi) * _sinh(2 * j * eta);
  }
  final chi = math.asin(math.sin(xp) / _cosh(ep));
  var phi = chi;
  for (var j = 1; j <= 3; j++) {
    phi += _delta[j - 1] * math.sin(2 * j * chi);
  }
  final lam0 = (zone * 6 - 183) * math.pi / 180;
  final lam = lam0 + math.atan2(_sinh(ep), math.cos(xp));
  return [lam * 180 / math.pi, phi * 180 / math.pi];
}

/// Parse "50N 542624 82178", "50 N 542624.3, 82178.7", "50M 542624mE 9917821mN".
/// The letter is read as the hemisphere for N and S; other letters are latitude bands (C–M south,
/// P–X north) — Kalimantan uses bands M (south of the equator) and N (north). Returns `[lon, lat]`.
List<double>? parseUtm(String input) {
  final m = RegExp(r'^\s*(\d{1,2})\s*([C-HJ-NP-X])\s*[,;\s]\s*(\d+(?:\.\d+)?)\s*(?:M?E)?\s*[,;\s]\s*(\d+(?:\.\d+)?)\s*(?:M?N)?\s*$')
      .firstMatch(input.trim().toUpperCase());
  if (m == null) return null;
  final zone = int.parse(m.group(1)!);
  if (zone < 1 || zone > 60) return null;
  final letter = m.group(2)!;
  final north = letter == 'N' || (letter != 'S' && letter.compareTo('N') > 0);
  final e = double.parse(m.group(3)!), n = double.parse(m.group(4)!);
  if (e < 100000 || e > 900000 || n < 0 || n > 10000000) return null;
  final ll = utmToLonLat(zone, north, e, n);
  return ll[1].abs() <= 84 ? ll : null;
}
