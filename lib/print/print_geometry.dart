/// Paper layouts, map extent and scale maths for the printed map. Pure Dart.
///
/// The layout follows a classic GIS print sheet (title block on top, the map frame on the left,
/// north arrow, legend and map information on the right, scale bar and credits at the bottom),
/// drawn for A3 and scaled down for A4. Everything is in millimetres, origin top-left.
library;

import 'dart:math' as math;

const kEarthRadius = 6378137.0; // WGS 84 / Pseudo-Mercator sphere

double mercX(double lon) => lon * math.pi / 180 * kEarthRadius;
double mercY(double lat) => kEarthRadius * math.log(math.tan(math.pi / 4 + lat * math.pi / 360));
double lonOfX(double x) => x / kEarthRadius * 180 / math.pi;
double latOfY(double y) => (2 * math.atan(math.exp(y / kEarthRadius)) - math.pi / 2) * 180 / math.pi;

/// Web Mercator metres per logical pixel at [zoom]: MapLibre's world is 512 logical pixels wide at zoom 0.
double metresPerPixel(double zoom) => 2 * math.pi * kEarthRadius / (512 * math.pow(2, zoom));

class MmRect {
  const MmRect(this.x, this.y, this.w, this.h);
  final double x, y, w, h;
  double get right => x + w;
  double get bottom => y + h;
  MmRect scaled(double k) => MmRect(x * k, y * k, w * k, h * k);
  @override
  String toString() => 'MmRect($x, $y, $w, $h)';
}

enum Paper { a4, a3 }

class PrintLayout {
  const PrintLayout({
    required this.paper,
    required this.landscape,
    required this.width,
    required this.height,
    required this.k,
    required this.title,
    required this.subtitle,
    required this.map,
    required this.north,
    required this.legend,
    required this.info,
    required this.scaleBar,
    required this.note,
    required this.credits,
  });

  final Paper paper;
  final bool landscape;
  final double width, height; // page, mm
  final double k; // text and line scale (1 on A3)
  final MmRect title, subtitle, map, north, legend, info, scaleBar, note, credits;

  String get paperName => '${paper == Paper.a3 ? 'A3' : 'A4'} ${landscape ? 'landscape' : 'portrait'}';
}

/// The sheet for [paper] in the chosen orientation. A4 is the A3 sheet scaled by 1/√2.
PrintLayout printLayout(Paper paper, {required bool landscape}) {
  final k = paper == Paper.a3 ? 1.0 : 1 / math.sqrt2;
  MmRect r(double x, double y, double w, double h) => MmRect(x, y, w, h).scaled(k);
  return landscape
      ? PrintLayout(
          paper: paper,
          landscape: true,
          width: 420 * k,
          height: 297 * k,
          k: k,
          title: r(10, 6, 335, 13),
          subtitle: r(10, 19, 335, 8),
          map: r(10, 30, 335, 243),
          north: r(371, 8, 24, 26),
          legend: r(354, 40, 58, 135),
          info: r(353, 178, 61, 95),
          scaleBar: r(12, 276, 90, 11),
          note: r(120, 278, 225, 7),
          credits: r(10, 288, 404, 6),
        )
      : PrintLayout(
          paper: paper,
          landscape: false,
          width: 297 * k,
          height: 420 * k,
          k: k,
          title: r(10, 6, 277, 13),
          subtitle: r(10, 19, 277, 8),
          map: r(10, 30, 277, 290),
          north: r(14, 340, 24, 26),
          legend: r(48, 337, 122, 70),
          info: r(174, 336, 113, 72),
          scaleBar: r(12, 323, 90, 11),
          note: r(110, 325, 177, 7),
          credits: r(10, 411, 277, 6),
        );
}

/// The printed area: a Web Mercator rectangle around the map centre.
class PrintExtent {
  PrintExtent.around({required double lon, required double lat, required double widthM, required double heightM})
      : x0 = mercX(lon) - widthM / 2,
        x1 = mercX(lon) + widthM / 2,
        y0 = mercY(lat) - heightM / 2,
        y1 = mercY(lat) + heightM / 2;

  final double x0, y0, x1, y1; // EPSG:3857 metres
  double get west => lonOfX(x0);
  double get east => lonOfX(x1);
  double get south => latOfY(y0);
  double get north => latOfY(y1);
  double get centreLat => latOfY((y0 + y1) / 2);
  double get centreLon => lonOfX((x0 + x1) / 2);
  double get widthM => x1 - x0;
  double get heightM => y1 - y0;

  /// Position of a point inside the frame as fractions (0,0 = top-left, 1,1 = bottom-right).
  (double, double) fraction(double lon, double lat) => ((mercX(lon) - x0) / widthM, (y1 - mercY(lat)) / heightM);
}

/// Ground metres per paper millimetre at the centre latitude (Mercator is true to scale only along
/// the centre parallel; the sheet says so).
double groundPerMm(PrintExtent e, double frameWidthMm) =>
    e.widthM * math.cos(e.centreLat * math.pi / 180) / frameWidthMm;

/// Scale denominator: 1 : n.
double scaleDenominator(PrintExtent e, double frameWidthMm) => groundPerMm(e, frameWidthMm) * 1000;

/// "1:25.000" style with three significant figures (dots as thousands separators, as on Indonesian maps).
String scaleText(double denominator) {
  if (denominator <= 0 || denominator.isNaN) return '—';
  final digits = denominator.round().toString().length;
  final unit = math.pow(10, math.max(0, digits - 3)).toInt();
  final n = (denominator / unit).round() * unit;
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '1:$b';
}

/// Scale bar: the longest 1-2-5 ground distance that fits in [maxMm], its paper length and label unit.
({double metres, double mm, bool km}) scaleBarFor(double groundPerMm, double maxMm) {
  final maxM = groundPerMm * maxMm;
  var step = math.pow(10, (math.log(maxM) / math.ln10).floor()).toDouble();
  var best = step;
  for (final f in [1, 2, 5, 10]) {
    if (step * f <= maxM) best = step * f;
  }
  return (metres: best, mm: best / groundPerMm, km: best >= 1000);
}

String distanceLabel(double metres, {required bool km}) {
  if (!km) return '${_trim(metres)} m';
  return '${_trim(metres / 1000)} km';
}

String _trim(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

/// Graticule spacing in degrees giving about [target] lines across [span] degrees.
double gridInterval(double span, {int target = 5}) {
  const steps = [
    0.0005, 0.001, 0.002, 0.0025, 0.005, 0.01, 0.02, 0.025, 0.05, 0.1, 0.2, 0.25, 0.5, //
    1.0, 2.0, 2.5, 5.0, 10.0, 15.0, 20.0, 30.0,
  ];
  for (final s in steps) {
    if (span / s <= target) return s;
  }
  return 45;
}

/// Grid values strictly inside (min, max) at [step].
List<double> gridValues(double min, double max, double step) {
  final out = <double>[];
  for (var v = (min / step).ceil() * step; v < max - 1e-12; v += step) {
    if (v > min + 1e-12) out.add(double.parse(v.toStringAsFixed(6)));
  }
  return out;
}

/// "117.25°E", "0.5°S" with as many decimals as the grid step needs.
String degreeLabel(double v, {required bool lat, required double step}) {
  var decimals = 0;
  while (decimals < 5 && ((step * math.pow(10, decimals)) - (step * math.pow(10, decimals)).round()).abs() > 1e-9) {
    decimals++;
  }
  final hemi = lat ? (v < 0 ? 'S' : (v > 0 ? 'N' : '')) : (v < 0 ? 'W' : (v > 0 ? 'E' : ''));
  return '${v.abs().toStringAsFixed(decimals)}°$hemi';
}

/// Snapshot size in logical pixels and the camera zoom that makes the printed frame show the
/// width the user sees on screen. [viewWidth] is the map's logical width on screen.
({int width, int height, double zoom}) snapshotPlan({
  required MmRect frame,
  required double viewWidth,
  required double zoom,
  required double pixelRatio,
  int longSidePx = 2400,
}) {
  final aspect = frame.w / frame.h;
  final pxW = aspect >= 1 ? longSidePx.toDouble() : longSidePx * aspect;
  final w = (pxW / pixelRatio).round();
  final h = (w / aspect).round();
  return (width: w, height: h, zoom: zoom + math.log(w / viewWidth) / math.ln2);
}

/// OGC WKT of EPSG:3857, written into the PDF so GIS software reads the map's coordinates.
const kWkt3857 = 'PROJCS["WGS 84 / Pseudo-Mercator",GEOGCS["WGS 84",DATUM["WGS_1984",'
    'SPHEROID["WGS 84",6378137,298.257223563,AUTHORITY["EPSG","7030"]],AUTHORITY["EPSG","6326"]],'
    'PRIMEM["Greenwich",0,AUTHORITY["EPSG","8901"]],UNIT["degree",0.0174532925199433,AUTHORITY["EPSG","9122"]],'
    'AUTHORITY["EPSG","4326"]],PROJECTION["Mercator_1SP"],PARAMETER["central_meridian",0],'
    'PARAMETER["scale_factor",1],PARAMETER["false_easting",0],PARAMETER["false_northing",0],'
    'UNIT["metre",1,AUTHORITY["EPSG","9001"]],AXIS["Easting",EAST],AXIS["Northing",NORTH],'
    'EXTENSION["PROJ4","+proj=merc +a=6378137 +b=6378137 +lat_ts=0 +lon_0=0 +x_0=0 +y_0=0 +k=1 +units=m +nadgrids=@null +wktext +no_defs"],'
    'AUTHORITY["EPSG","3857"]]';
