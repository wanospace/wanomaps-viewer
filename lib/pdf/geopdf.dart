/// Georeferenced PDF detection (ISO 32000-2 geospatial viewports: /VP → /Measure /GEO). Pure Dart.
///
/// Reads just enough of the PDF object graph (plain objects and compressed object streams) to find
/// each page's viewports, their /BBox, and the /GPTS (lat, lon) ↔ /LPTS (unit square) control points.
/// An affine fit maps the viewport corners to longitude/latitude, which MapLibre then draws as an
/// image overlay. Rendering pixels is done elsewhere (platform PDF renderer).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

class PdfRef {
  const PdfRef(this.num);
  final int num;
  @override
  String toString() => '$num R';
}

class PdfName {
  const PdfName(this.name);
  final String name;
  @override
  bool operator ==(Object other) => other is PdfName && other.name == name;
  @override
  int get hashCode => name.hashCode;
  @override
  String toString() => '/$name';
}

/// A georeferenced viewport of one page.
class GeoViewport {
  GeoViewport({
    required this.pageIndex,
    required this.mediaBox,
    required this.bbox,
    required this.corners,
    required this.name,
    required this.datum,
    required this.ax,
    required this.ay,
    this.flipU = false,
    this.flipV = false,
  });

  final int pageIndex; // 0-based
  final List<double> mediaBox; // x0 y0 x1 y1 (PDF points, origin bottom-left)
  final List<double> bbox; // viewport x0 y0 x1 y1 (PDF points)
  /// [lon, lat] of the viewport's top-left, top-right, bottom-right, bottom-left (MapLibre image order).
  final List<List<double>> corners;
  final String name, datum;
  final List<double> ax, ay; // lon/lat = a0·u + a1·v + a2 over the viewport unit square
  final bool flipU, flipV; // LPTS axes run opposite to the page axes

  /// Longitude/latitude of a point given in PDF page units (points, origin bottom-left).
  List<double> lonLatAtPdf(double x, double y) {
    var u = (x - bbox[0]) / (bbox[2] - bbox[0]), v = (y - bbox[1]) / (bbox[3] - bbox[1]);
    if (flipU) u = 1 - u;
    if (flipV) v = 1 - v;
    return [ax[0] * u + ax[1] * v + ax[2], ay[0] * u + ay[1] * v + ay[2]];
  }

  double get area => (bbox[2] - bbox[0]).abs() * (bbox[3] - bbox[1]).abs();
}

class GeoPdfInfo {
  GeoPdfInfo(this.pageCount, this.viewports, this.notes);
  final int pageCount;
  final List<GeoViewport> viewports;
  final List<String> notes;
  bool get isGeo => viewports.isNotEmpty;

  /// The main map frame: the largest geo viewport of the first georeferenced page.
  GeoViewport? get primary {
    if (viewports.isEmpty) return null;
    final page = viewports.map((v) => v.pageIndex).reduce(math.min);
    return viewports.where((v) => v.pageIndex == page).reduce((a, b) => a.area >= b.area ? a : b);
  }
}

// ------------------------------------------------------------------ tokenizer / parser
class _Parser {
  _Parser(this.s, [this.i = 0]);
  final String s; // latin1-decoded bytes
  int i;

  static bool _ws(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;
  static bool _delim(int c) => '()<>[]{}/%'.codeUnits.contains(c);

  void skip() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (_ws(c)) {
        i++;
      } else if (c == 0x25) {
        while (i < s.length && s.codeUnitAt(i) != 0x0A && s.codeUnitAt(i) != 0x0D) {
          i++;
        }
      } else {
        break;
      }
    }
  }

  String _regular() {
    final start = i;
    while (i < s.length && !_ws(s.codeUnitAt(i)) && !_delim(s.codeUnitAt(i))) {
      i++;
    }
    return s.substring(start, i);
  }

  Object? value() {
    skip();
    if (i >= s.length) return null;
    final c = s[i];
    if (c == '/') {
      i++;
      return PdfName(_regular());
    }
    if (c == '[') {
      i++;
      final list = <Object?>[];
      while (true) {
        skip();
        if (i >= s.length) return list;
        if (s[i] == ']') {
          i++;
          return list;
        }
        list.add(value());
      }
    }
    if (c == '<' && i + 1 < s.length && s[i + 1] == '<') {
      i += 2;
      final map = <String, Object?>{};
      while (true) {
        skip();
        if (i >= s.length) return map;
        if (s.startsWith('>>', i)) {
          i += 2;
          return map;
        }
        final k = value();
        if (k is! PdfName) return map; // malformed
        map[k.name] = value();
      }
    }
    if (c == '<') {
      final end = s.indexOf('>', i);
      final hex = s.substring(i + 1, end < 0 ? s.length : end).replaceAll(RegExp(r'\s'), '');
      i = end < 0 ? s.length : end + 1;
      final bytes = <int>[for (var k = 0; k + 1 < hex.length; k += 2) int.tryParse(hex.substring(k, k + 2), radix: 16) ?? 0];
      return latin1.decode(bytes);
    }
    if (c == '(') {
      i++;
      final b = StringBuffer();
      var depth = 1;
      while (i < s.length && depth > 0) {
        final ch = s[i];
        if (ch == '\\' && i + 1 < s.length) {
          b.write(s[i + 1]);
          i += 2;
          continue;
        }
        if (ch == '(') depth++;
        if (ch == ')') depth--;
        if (depth > 0) b.write(ch);
        i++;
      }
      return b.toString();
    }
    final tok = _regular();
    if (tok.isEmpty) {
      i++; // stray delimiter
      return null;
    }
    if (tok == 'true') return true;
    if (tok == 'false') return false;
    if (tok == 'null') return null;
    final n = num.tryParse(tok);
    if (n != null && n is int) {
      // possible "n g R"
      final save = i;
      skip();
      final g = _regular();
      skip();
      if (int.tryParse(g) != null && i < s.length && s[i] == 'R' && (i + 1 >= s.length || !RegExp(r'[A-Za-z0-9]').hasMatch(s[i + 1]))) {
        i++;
        return PdfRef(n);
      }
      i = save;
      return n;
    }
    return n ?? tok;
  }
}

// ------------------------------------------------------------------ document model
class _PdfDoc {
  _PdfDoc(this.bytes) : text = latin1.decode(bytes, allowInvalid: true) {
    _scan();
  }

  final Uint8List bytes;
  final String text;
  final Map<int, Object?> objects = {};
  final Map<int, Uint8List> streams = {}; // raw (still encoded) stream data of plain objects

  void _scan() {
    final re = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    for (final m in re.allMatches(text)) {
      final num = int.parse(m.group(1)!);
      final p = _Parser(text, m.end);
      final v = p.value();
      objects[num] = v; // later definitions (incremental updates) win
      p.skip();
      if (v is Map && text.startsWith('stream', p.i)) {
        var start = p.i + 6;
        if (start < text.length && text[start] == '\r') start++;
        if (start < text.length && text[start] == '\n') start++;
        final len = v['Length'];
        var end = len is int && start + len <= bytes.length && text.startsWith('endstream', _skipWs(start + len)) ? start + len : -1;
        if (end < 0) {
          end = text.indexOf('endstream', start);
          if (end < 0) continue;
          while (end > start && (text[end - 1] == '\n' || text[end - 1] == '\r')) {
            end--;
          }
        }
        streams[num] = Uint8List.sublistView(bytes, start, end);
      }
    }
    // compressed object streams (PDF 1.5+)
    for (final e in streams.entries.toList()) {
      final dict = objects[e.key];
      if (dict is! Map || dict['Type'] != const PdfName('ObjStm')) continue;
      final data = _decode(dict, e.value);
      if (data == null) continue;
      final st = latin1.decode(data, allowInvalid: true);
      final n = dict['N'], first = dict['First'];
      if (n is! int || first is! int) continue;
      final header = _Parser(st);
      final pairs = <(int, int)>[];
      for (var k = 0; k < n; k++) {
        final a = header.value(), b = header.value();
        if (a is int && b is int) pairs.add((a, b));
      }
      for (final (num, off) in pairs) {
        objects.putIfAbsent(num, () => _Parser(st, first + off).value());
      }
    }
  }

  int _skipWs(int k) {
    while (k < text.length && ' \r\n\t'.contains(text[k])) {
      k++;
    }
    return k;
  }

  Uint8List? _decode(Map dict, Uint8List raw) {
    final f = dict['Filter'];
    final filters = f is List ? f : [f];
    var data = raw;
    for (final x in filters) {
      if (x == null) continue;
      if (x == const PdfName('FlateDecode')) {
        try {
          data = Uint8List.fromList(ZLibCodec().decode(data));
        } catch (_) {
          try {
            data = Uint8List.fromList(ZLibCodec(raw: true).decode(data.sublist(2)));
          } catch (_) {
            return null;
          }
        }
      } else {
        return null; // other filters do not occur on object streams in practice
      }
    }
    return data;
  }

  Object? resolve(Object? v, [int depth = 0]) {
    while (v is PdfRef && depth++ < 32) {
      v = objects[v.num];
    }
    return v;
  }

  List<double>? numbers(Object? v) {
    final r = resolve(v);
    if (r is! List) return null;
    final out = <double>[];
    for (final x in r) {
      final y = resolve(x);
      if (y is! num) return null;
      out.add(y.toDouble());
    }
    return out;
  }

  /// Pages in document order (walks the page tree from the catalogue; falls back to /Type /Page objects).
  List<Map> pages() {
    final out = <Map>[];
    Map? catalog;
    for (final o in objects.values) {
      if (o is Map && o['Type'] == const PdfName('Catalog')) catalog = o;
    }
    void walk(Object? node, int depth) {
      final n = resolve(node);
      if (n is! Map || depth > 64) return;
      if (n['Type'] == const PdfName('Page')) {
        out.add(n);
      } else {
        for (final k in (resolve(n['Kids']) as List? ?? const [])) {
          walk(k, depth + 1);
        }
      }
    }

    if (catalog != null) walk(catalog['Pages'], 0);
    if (out.isEmpty) {
      out.addAll(objects.values.whereType<Map>().where((o) => o['Type'] == const PdfName('Page')));
    }
    return out;
  }

  List<double>? inherited(Map page, String key) {
    Object? node = page;
    for (var k = 0; k < 32 && node is Map; k++) {
      final v = numbers(node[key]);
      if (v != null) return v;
      node = resolve(node['Parent']);
    }
    return null;
  }
}

/// Least-squares affine fit of target = A·[x, y, 1] over ≥ 3 point pairs.
List<double>? _affine(List<List<double>> src, List<double> target) {
  // normal equations (3×3)
  final m = List.generate(3, (_) => List.filled(4, 0.0));
  for (var k = 0; k < src.length; k++) {
    final r = [src[k][0], src[k][1], 1.0];
    for (var a = 0; a < 3; a++) {
      for (var b = 0; b < 3; b++) {
        m[a][b] += r[a] * r[b];
      }
      m[a][3] += r[a] * target[k];
    }
  }
  for (var c = 0; c < 3; c++) {
    var p = c;
    for (var r = c + 1; r < 3; r++) {
      if (m[r][c].abs() > m[p][c].abs()) p = r;
    }
    if (m[p][c].abs() < 1e-12) return null;
    final t = m[c];
    m[c] = m[p];
    m[p] = t;
    for (var r = 0; r < 3; r++) {
      if (r == c) continue;
      final f = m[r][c] / m[c][c];
      for (var k = c; k < 4; k++) {
        m[r][k] -= f * m[c][k];
      }
    }
  }
  return [for (var r = 0; r < 3; r++) m[r][3] / m[r][r]];
}

GeoPdfInfo readGeoPdf(Uint8List bytes) {
  final notes = <String>[];
  if (bytes.length < 8 || latin1.decode(bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
    throw const FormatException('Not a PDF file.');
  }
  final doc = _PdfDoc(bytes);
  final pages = doc.pages();
  final viewports = <GeoViewport>[];
  var sawLgi = false;
  for (final (pi, page) in pages.indexed) {
    if (page.containsKey('LGIDict')) sawLgi = true;
    final vps = doc.resolve(page['VP']);
    if (vps is! List) continue;
    final media = doc.inherited(page, 'MediaBox') ?? const [0, 0, 612, 792];
    for (final vpRef in vps) {
      final vp = doc.resolve(vpRef);
      if (vp is! Map) continue;
      final measure = doc.resolve(vp['Measure']);
      final bbox = doc.numbers(vp['BBox']);
      if (measure is! Map || bbox == null || bbox.length != 4) continue;
      if (measure['Subtype'] != const PdfName('GEO')) continue;
      final gpts = doc.numbers(measure['GPTS']);
      final lpts = doc.numbers(measure['LPTS']) ?? const [0, 0, 0, 1, 1, 1, 1, 0];
      if (gpts == null || gpts.length < 6 || gpts.length != lpts.length) {
        notes.add('Page ${pi + 1}: a geospatial viewport has incomplete control points and was skipped.');
        continue;
      }
      // GPTS are (lat, lon) pairs; tolerate writers that swapped them
      final latLon = <List<double>>[for (var k = 0; k + 1 < gpts.length; k += 2) [gpts[k], gpts[k + 1]]];
      final swapped = latLon.any((p) => p[0].abs() > 90) && latLon.every((p) => p[1].abs() <= 90);
      final lons = [for (final p in latLon) swapped ? p[0] : p[1]];
      final lats = [for (final p in latLon) swapped ? p[1] : p[0]];
      final src = [for (var k = 0; k + 1 < lpts.length; k += 2) [lpts[k], lpts[k + 1]]];
      final ax = _affine(src, lons), ay = _affine(src, lats);
      if (ax == null || ay == null) continue;
      // LPTS are relative to the BBox as written: a writer that lists BBox top-down (y0 > y1) measures
      // v from the top. And a map is never mirrored — if the fit still describes a mirror image, the
      // writer's v axis runs top-down anyway: flip it (otherwise the map shows up north-south inverted).
      final flipU = bbox[2] < bbox[0];
      var flipV = bbox[3] < bbox[1];
      final det = (ax[0] * ay[1] - ax[1] * ay[0]) * (flipU ? -1 : 1) * (flipV ? -1 : 1);
      if (det < 0) {
        flipV = !flipV;
        notes.add('Page ${pi + 1}: the map frame is stored upside down in the file; it was turned north-up.');
      }
      List<double> at(double u, double v) {
        if (flipU) u = 1 - u;
        if (flipV) v = 1 - v;
        return [ax[0] * u + ax[1] * v + ax[2], ay[0] * u + ay[1] * v + ay[2]];
      }

      final corners = [at(0, 1), at(1, 1), at(1, 0), at(0, 0)];
      if (corners.any((c) => c[0].abs() > 180 || c[1].abs() > 90 || c.any((x) => x.isNaN))) continue;
      final gcs = doc.resolve(measure['GCS']);
      final wkt = gcs is Map ? (doc.resolve(gcs['WKT']) as String? ?? '') : '';
      final datum = RegExp(r'DATUM\["([^"]+)"').firstMatch(wkt)?.group(1) ?? '';
      viewports.add(GeoViewport(
        pageIndex: pi,
        mediaBox: media,
        bbox: [math.min(bbox[0], bbox[2]), math.min(bbox[1], bbox[3]), math.max(bbox[0], bbox[2]), math.max(bbox[1], bbox[3])],
        corners: corners,
        name: doc.resolve(vp['Name']) as String? ?? '',
        datum: datum,
        ax: ax,
        ay: ay,
        flipU: flipU,
        flipV: flipV,
      ));
    }
  }
  if (viewports.isEmpty && sawLgi) {
    notes.add('This PDF uses the older TerraGo/LGIDict georeferencing, which is not supported yet. '
        'Add it to a project in WanoMaps Builder instead (QGIS reads it).');
  }
  final datums = viewports.map((v) => v.datum).where((d) => d.isNotEmpty && !RegExp('WGS.?84', caseSensitive: false).hasMatch(d));
  if (datums.isNotEmpty) {
    notes.add('Map datum ${datums.first}: positions may be shifted by a few metres (no datum transformation).');
  }
  return GeoPdfInfo(pages.length, viewports, notes);
}
