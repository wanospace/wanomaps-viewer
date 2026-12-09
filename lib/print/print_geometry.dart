/// Paper layouts, map extent and scale maths for the printed map. Pure Dart.
///
/// The layout follows a classic GIS print sheet (title block on top, the map frame on the left,
/// north arrow, legend and map information on the right, scale bar and credits at the bottom),
/// drawn for A3 and scaled down for A4. Everything is in millimetres, origin top-left.
library;

import 'dart:math' as math;

import '../geo/utm.dart';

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

/// Where things go on the sheet: the map frame and one panel with title, north arrow, scale,
/// legend and map information (to the right of the map in landscape, under it in portrait).
class PrintLayout {
  const PrintLayout({
    required this.paper,
    required this.landscape,
    required this.width,
    required this.height,
    required this.k,
    required this.map,
    required this.panel,
  });

  final Paper paper;
  final bool landscape;
  final double width, height; // page, mm
  final double k; // text and line scale (1 on A3)
  final MmRect map, panel;

  /// Neat line round the sheet.
  MmRect get border => MmRect(5 * k, 5 * k, width - 10 * k, height - 10 * k);

  /// Longest scale bar that fits in the panel.
  double get scaleBarMaxMm => (landscape ? panel.w - 30 * k : 62 * k);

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
          map: r(10, 10, 314, 277),
          panel: r(328, 10, 82, 277),
        )
      : PrintLayout(
          paper: paper,
          landscape: false,
          width: 297 * k,
          height: 420 * k,
          k: k,
          map: r(10, 10, 277, 318),
          panel: r(10, 332, 277, 78),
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
  // round degree-minute-second intervals, so every grid line has a whole DMS value
  const steps = [
    1 / 3600, 2 / 3600, 5 / 3600, 10 / 3600, 15 / 3600, 30 / 3600, //
    1 / 60, 2 / 60, 5 / 60, 10 / 60, 15 / 60, 30 / 60, //
    1.0, 2.0, 5.0, 10.0, 15.0, 20.0, 30.0,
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
/// Full degrees, minutes and seconds: 117°15'00"E.
String degreeLabel(double v, {required bool lat, required double step}) {
  final total = (v.abs() * 3600).round();
  final d = total ~/ 3600, m = (total % 3600) ~/ 60, s = total % 60;
  String two(int x) => x.toString().padLeft(2, '0');
  final hemi = lat ? (v < 0 ? 'S' : (v > 0 ? 'N' : '')) : (v < 0 ? 'W' : (v > 0 ? 'E' : ''));
  return "$d°${two(m)}'${two(s)}\"$hemi";
}

/// A UTM grid line: its easting or northing in metres and its course across the frame as frame
/// fractions (0,0 top-left), sampled because UTM lines bend slightly on the Web Mercator image.
typedef UtmLine = (double value, List<(double, double)> path);

/// UTM grid in the zone of the frame's centre, about [target] lines across. Northings stay
/// continuous across the equator: in a southern zone, points north of it get northings above
/// 10 000 000 m, as when the southern zone is extended.
({int zone, bool north, double step, List<UtmLine> eastings, List<UtmLine> northings}) utmGridLines(PrintExtent e, {int target = 5}) {
  final zone = utmZone(e.centreLon), north = e.centreLat >= 0;
  (double, double) en(double lon, double lat) {
    final u = lonLatToUtm(lon, lat, zone: zone);
    return (u.easting, u.north == north ? u.northing : u.northing + (north ? -1e7 : 1e7));
  }

  final corners = [en(e.west, e.south), en(e.west, e.north), en(e.east, e.south), en(e.east, e.north)];
  // the frame's edges bulge in UTM: widen by a step so lines reach every corner (clipped when drawn)
  var minE = corners.map((c) => c.$1).reduce(math.min), maxE = corners.map((c) => c.$1).reduce(math.max);
  var minN = corners.map((c) => c.$2).reduce(math.min), maxN = corners.map((c) => c.$2).reduce(math.max);
  const steps = <double>[10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 100000];
  final span = math.max(maxE - minE, maxN - minN);
  final step = steps.firstWhere((s) => span / s <= target, orElse: () => 100000);
  minE -= step;
  maxE += step;
  minN -= step;
  maxN += step;
  List<(double, double)> path(double Function(double t) east, double Function(double t) northing) => [
        for (var i = 0; i <= 24; i++)
          _fraction(e, utmToLonLat(zone, north, east(i / 24), northing(i / 24))),
      ];
  return (
    zone: zone,
    north: north,
    step: step,
    eastings: [
      for (final v in gridValues(minE, maxE, step)) (v, path((_) => v, (t) => minN + (maxN - minN) * t)),
    ],
    northings: [
      for (final v in gridValues(minN, maxN, step)) (v, path((t) => minE + (maxE - minE) * t, (_) => v)),
    ],
  );
}

(double, double) _fraction(PrintExtent e, List<double> lonLat) => e.fraction(lonLat[0], lonLat[1]);

/// Where a grid line crosses the frame edge `x = edge` (vertical: false) or `y = edge` (vertical:
/// true), as the other fraction; null if it does not cross inside the frame.
double? edgeCrossing(List<(double, double)> path, double edge, {required bool atY}) {
  for (var i = 1; i < path.length; i++) {
    final (ax, ay) = path[i - 1];
    final (bx, by) = path[i];
    final a = atY ? ay : ax, b = atY ? by : bx;
    if ((a - edge) * (b - edge) > 0 || a == b) continue;
    final t = (edge - a) / (b - a);
    final other = atY ? ax + (bx - ax) * t : ay + (by - ay) * t;
    return other >= 0 && other <= 1 ? other : null;
  }
  return null;
}

/// "542 000": UTM metres with spaces between thousands, as on topographic sheets.
String utmLabel(double v) => v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');

/// Snapshot size in logical pixels and the camera zoom that makes the printed frame show the
/// width the user sees on screen. [viewWidth] is the map's logical width on screen.
/// Paper millimetres per logical pixel: Android draws 160 logical pixels per inch.
// shortcut: assumes the nominal 160 dpi; real screens differ a little, which only shifts the on-screen 1:x.
const kMmPerLogicalPx = 25.4 / 160;

/// The scale the map is shown at on screen (1 : n), from ground metres per logical pixel.
double screenScale(double groundMPerPx) => groundMPerPx * 1000 / kMmPerLogicalPx;

/// The zoom at which a snapshot [widthPx] wide fills a frame [frameWmm] wide at 1 : [scale] around latitude [lat].
double zoomForScale({required double scale, required double frameWmm, required int widthPx, required double lat}) {
  final groundM = frameWmm / 1000 * scale; // ground width of the frame
  final mercM = groundM / math.cos(lat * math.pi / 180);
  return math.log(2 * math.pi * kEarthRadius * widthPx / (512 * mercM)) / math.ln2;
}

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
