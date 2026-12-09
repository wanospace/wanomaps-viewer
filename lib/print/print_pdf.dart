/// The printed map as a georeferenced PDF. Pure Dart (package:pdf), so it runs in tests.
///
/// The map frame carries an ISO 32000 geospatial viewport (/VP → /Measure /GEO, EPSG:3857), which
/// QGIS/GDAL, Avenza Maps and Acrobat read: coordinates measured on the PDF are real coordinates.
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
// The geospatial dictionaries need the low-level PDF objects, which package:pdf does not export.
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/array.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/dict.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/num.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/string.dart';
import 'package:pdf/widgets.dart' as pw;

import 'print_geometry.dart';

/// How a legend row is drawn.
enum LegendSymbol { none, point, line, fill, classes }

class LegendEntry {
  const LegendEntry(this.title, {this.symbol = LegendSymbol.none, this.color = 0xFF607D8B, this.classes = const [], this.note});
  final String title;
  final LegendSymbol symbol;
  final int color; // ARGB
  final List<(String, int)> classes; // class label, ARGB colour (for [LegendSymbol.classes])
  final String? note; // small line under the entry: date, source, caveat
}

/// Everything the sheet shows. All text is already in the user's language.
class PrintSheet {
  const PrintSheet({
    required this.layout,
    required this.extent,
    required this.mapImage,
    required this.title,
    required this.subtitle,
    required this.legendTitle,
    required this.legend,
    required this.infoTitle,
    required this.info,
    required this.northLabel,
    required this.scaleLabel,
    required this.note,
    required this.credits,
    this.disclaimer = '',
    this.brand = 'WANOMAPS',
    this.logo,
    this.creator = 'WanoMaps',
    this.utmGrid = false,
  });

  final PrintLayout layout;
  final PrintExtent extent;
  final Uint8List mapImage; // PNG or JPEG covering exactly [extent], north up
  final Uint8List? logo; // the WanoMaps mark (PNG), drawn small in a corner of the map as a watermark
  final String title, subtitle, legendTitle, infoTitle, northLabel, scaleLabel, note, credits, disclaimer, brand, creator;
  final List<LegendEntry> legend;
  final List<(String, String)> info; // label, value
  final bool utmGrid; // UTM grid in the zone of the centre instead of the degree grid
}

const _mm = PdfPageFormat.mm;
// same palette as the Discover maps: cream paper, warm ink, gold rules and frame
const _ink = PdfColor.fromInt(0xFF2E2A24);
const _muted = PdfColor.fromInt(0xFF5A5246);
const _rule = PdfColor.fromInt(0xFFC6A45A);
const _brand = PdfColor.fromInt(0xFF8A6D2F);
const _paper = PdfColor.fromInt(0xFFF4EFE3);
const _wmInk = PdfColor.fromInt(0xFF1A1A1A);

/// Built-in PDF fonts cover Latin-1 only: map the few other characters the app uses.
String pdfSafe(String s) {
  const swap = {'–': '-', '—': '-', '…': '...', '’': "'", '‘': "'", '“': '"', '”': '"', '≥': '>=', '≤': '<=', '−': '-', '×': 'x', '•': '·'};
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    if (r <= 0xFF) {
      b.write(c);
    } else {
      b.write(swap[c] ?? '?');
    }
  }
  return b.toString();
}

/// The ISO 32000 viewport that georeferences [frame] on a page [pageHeightMm] tall.
PdfDict geoViewport(MmRect frame, double pageHeightMm, PrintExtent e) {
  final x0 = frame.x * _mm, x1 = frame.right * _mm;
  final y0 = (pageHeightMm - frame.bottom) * _mm, y1 = (pageHeightMm - frame.y) * _mm;
  return PdfDict({
    '/Type': const PdfName('/Viewport'),
    '/BBox': PdfArray.fromNum([x0, y0, x1, y1]),
    '/Name': PdfString.fromString('Map'),
    '/Measure': PdfDict({
      '/Type': const PdfName('/Measure'),
      '/Subtype': const PdfName('/GEO'),
      '/Bounds': PdfArray.fromNum([0, 0, 0, 1, 1, 1, 1, 0]),
      // lower-left, upper-left, upper-right, lower-right of the frame: latitude, longitude
      '/GPTS': PdfArray.fromNum([e.south, e.west, e.north, e.west, e.north, e.east, e.south, e.east]),
      '/LPTS': PdfArray.fromNum([0, 0, 0, 1, 1, 1, 1, 0]),
      '/GCS': PdfDict({
        '/Type': const PdfName('/PROJCS'),
        '/EPSG': const PdfNum(3857),
        '/WKT': PdfString.fromString(kWkt3857),
      }),
    }),
  });
}

Future<Uint8List> buildPrintPdf(PrintSheet s) async {
  final l = s.layout;
  final k = l.k;
  final doc = pw.Document(title: pdfSafe(s.title), creator: s.creator, subject: pdfSafe(s.subtitle));
  final image = pw.MemoryImage(s.mapImage);

  pw.Widget at(MmRect r, pw.Widget child) =>
      pw.Positioned(left: r.x * _mm, top: r.y * _mm, child: pw.SizedBox(width: r.w * _mm, height: r.h * _mm, child: child));
  pw.TextStyle st(double size, {bool bold = false, PdfColor color = _ink, double spacing = 0}) => pw.TextStyle(
      fontSize: size * k,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
      lineSpacing: 1.1 * k,
      letterSpacing: spacing * k);
  pw.Widget txt(String t, double size, {bool bold = false, PdfColor color = _ink, pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Text(pdfSafe(t), style: st(size, bold: bold, color: color), textAlign: align);
  pw.Widget gap(double mm) => pw.SizedBox(height: mm * k * _mm, width: mm * k * _mm);
  pw.Widget rule() => pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: 2.4 * k * _mm), child: pw.Container(height: 0.5 * k, color: _rule));
  pw.Widget heading(String t) => pw.Padding(
      padding: pw.EdgeInsets.only(bottom: 1.6 * k * _mm), child: pw.Text(pdfSafe(t), style: st(8.5, bold: true, spacing: 0.6)));

  final e = s.extent;
  final step = gridInterval(e.east - e.west, target: l.landscape ? 6 : 5);
  final stepLat = gridInterval(e.north - e.south, target: l.landscape ? 5 : 6);
  final lons = gridValues(e.west, e.east, step), lats = gridValues(e.south, e.north, stepLat);
  final utm = s.utmGrid ? utmGridLines(e, target: l.landscape ? 6 : 5) : null;
  final gpm = groundPerMm(e, l.map.w);
  final bar = scaleBarFor(gpm, l.scaleBarMaxMm);

  // ---- panel pieces
  final titleBlock = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    pw.Text(pdfSafe(s.brand.toUpperCase()), style: st(7, color: _brand, spacing: 1.8)),
    gap(1.2),
    pw.Text(pdfSafe(s.title), style: st(l.landscape ? 19 : 21).copyWith(font: pw.Font.timesBold(), lineSpacing: 0)),
    gap(1),
    pw.Text(pdfSafe(s.subtitle), style: st(9, color: _muted).copyWith(font: pw.Font.timesItalic())),
    gap(2.2),
    pw.Container(width: 26 * k * _mm, height: 0.9 * k, color: _rule),
  ]);

  final north = pw.SizedBox(
    width: 12 * k * _mm,
    child: pw.Column(children: [
      pw.SizedBox(
        width: 12 * k * _mm,
        height: 14 * k * _mm,
        child: pw.CustomPaint(painter: (g, size) {
          final cx = size.x / 2, top = size.y, w = size.y * 0.5;
          g.setFillColor(_ink);
          g.moveTo(cx, top);
          g.lineTo(cx - w / 2, 0);
          g.lineTo(cx, size.y * 0.24);
          g.closePath();
          g.fillPath();
          g.setFillColor(PdfColors.white);
          g.setStrokeColor(_ink);
          g.setLineWidth(0.6 * k);
          g.moveTo(cx, top);
          g.lineTo(cx + w / 2, 0);
          g.lineTo(cx, size.y * 0.24);
          g.closePath();
          g.fillAndStrokePath();
        }),
      ),
      gap(0.6),
      txt(s.northLabel, 7, bold: true, align: pw.TextAlign.center),
    ]),
  );

  final barW = bar.mm * _mm;
  final scaleBlock = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    txt('${s.scaleLabel} ${scaleText(gpm * 1000)}', 9.5, bold: true),
    gap(1.6),
    pw.SizedBox(
      width: barW + 16 * k * _mm,
      height: 7 * k * _mm,
      child: pw.Stack(children: [
        pw.Positioned(
          left: 0,
          top: 0,
          child: pw.SizedBox(
            width: barW,
            height: 2 * k * _mm,
            child: pw.CustomPaint(painter: (g, size) {
              for (var i = 0; i < 4; i++) {
                g.setFillColor(i.isEven ? _ink : PdfColors.white);
                g.drawRect(size.x * i / 4, 0, size.x / 4, size.y);
                g.fillPath();
              }
              g.setStrokeColor(_ink);
              g.setLineWidth(0.5 * k);
              g.drawRect(0, 0, size.x, size.y);
              g.strokePath();
            }),
          ),
        ),
        for (final (f, label) in [
          (0.0, '0'),
          (0.5, distanceLabel(bar.metres / 2, km: bar.km)),
          (1.0, distanceLabel(bar.metres, km: bar.km)),
        ])
          pw.Positioned(
            left: f == 0 ? 0 : barW * f - 8 * k * _mm,
            top: 2.8 * k * _mm,
            child: pw.SizedBox(
                width: f == 0 ? 8 * k * _mm : 16 * k * _mm,
                child: txt(label, 6.5, align: f == 0 ? pw.TextAlign.left : pw.TextAlign.center)),
          ),
      ]),
    ),
  ]);

  final orientation = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
    north,
    gap(5),
    pw.Expanded(child: scaleBlock),
  ]);

  pw.Widget legendBlock({required int columns, required double widthMm}) {
    final colW = (widthMm - (columns - 1) * 4 * k) / columns;
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      heading(s.legendTitle),
      pw.Wrap(spacing: 4 * k * _mm, children: [
        for (final entry in s.legend) pw.SizedBox(width: colW * _mm, child: _legendRow(entry, k, colW, txt)),
      ]),
    ]);
  }

  final infoBlock = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    heading(s.infoTitle),
    pw.Table(
      columnWidths: {0: pw.FixedColumnWidth(21 * k * _mm), 1: const pw.FlexColumnWidth()},
      children: [
        for (final (label, value) in s.info)
          pw.TableRow(children: [
            pw.Padding(padding: pw.EdgeInsets.only(bottom: 1.1 * k * _mm, right: 1.5 * k * _mm), child: txt(label, 6.6, color: _muted)),
            pw.Padding(padding: pw.EdgeInsets.only(bottom: 1.1 * k * _mm), child: txt(value, 6.6)),
          ]),
      ],
    ),
    if (s.disclaimer.isNotEmpty) ...[gap(1), txt(s.disclaimer, 6, color: _muted)],
  ]);

  final footer = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    txt(s.note, 5.8, color: _muted),
    gap(0.8),
    txt(s.credits, 5.8, color: _muted),
  ]);

  final pad = 4 * k;
  final pw.Widget panel = l.landscape
      ? pw.Container(
          padding: pw.EdgeInsets.all(pad * _mm),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _rule, width: 0.5 * k)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            titleBlock,
            rule(),
            orientation,
            rule(),
            pw.Expanded(child: legendBlock(columns: 1, widthMm: l.panel.w - 2 * pad)),
            rule(),
            infoBlock,
            rule(),
            footer,
          ]),
        )
      : pw.Container(
          padding: pw.EdgeInsets.all(pad * _mm),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _rule, width: 0.5 * k)),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.SizedBox(
              width: 76 * k * _mm,
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                titleBlock,
                rule(),
                orientation,
                pw.Spacer(),
                footer,
              ]),
            ),
            _vRule(k),
            pw.Expanded(child: legendBlock(columns: 2, widthMm: l.panel.w - 2 * pad - 76 * k - 86 * k - 2 * 7 * k)),
            _vRule(k),
            pw.SizedBox(width: 86 * k * _mm, child: infoBlock),
          ]),
        );

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(l.width * _mm, l.height * _mm),
    margin: pw.EdgeInsets.zero,
    build: (ctx) {
      ctx.page.params['/VP'] = PdfArray([geoViewport(l.map, l.height, e)]);
      final m = l.map;
      return pw.Stack(children: [
        at(MmRect(0, 0, l.width, l.height), pw.Container(color: _paper)),
        at(l.border, pw.Container(decoration: pw.BoxDecoration(border: pw.Border.all(color: _ink, width: 0.7 * k)))),
        // the map, its grid and frame
        at(m, pw.Image(image, fit: pw.BoxFit.fill)),
        at(m, pw.CustomPaint(painter: (g, size) {
          void lines() {
            if (utm != null) {
              for (final (_, path) in [...utm.eastings, ...utm.northings]) {
                g.moveTo(path.first.$1 * size.x, (1 - path.first.$2) * size.y);
                for (final (x, y) in path.skip(1)) {
                  g.lineTo(x * size.x, (1 - y) * size.y);
                }
              }
              return;
            }
            for (final lon in lons) {
              final x = e.fraction(lon, e.centreLat).$1 * size.x;
              g.moveTo(x, 0);
              g.lineTo(x, size.y);
            }
            for (final lat in lats) {
              final y = (1 - e.fraction(e.centreLon, lat).$2) * size.y;
              g.moveTo(0, y);
              g.lineTo(size.x, y);
            }
          }

          g.saveContext(); // UTM lines are drawn past the frame and clipped to it
          g.drawRect(0, 0, size.x, size.y);
          g.clipPath();
          g.setStrokeColor(const PdfColor(1, 1, 1, 0.85));
          g.setLineWidth(0.9 * k);
          lines();
          g.strokePath();
          g.setStrokeColor(const PdfColor(0.2, 0.2, 0.2, 0.7));
          g.setLineWidth(0.35 * k);
          lines();
          g.strokePath();
          g.restoreContext();
          g.setStrokeColor(_rule);
          g.setLineWidth(0.9 * k);
          g.drawRect(0, 0, size.x, size.y);
          g.strokePath();
        })),
        // small watermark: the mark and the name, bottom right inside the map
        pw.Positioned(
          right: (l.width - m.right + 2.5 * k) * _mm,
          bottom: (l.height - m.bottom + 7 * k) * _mm, // above the bottom grid labels
          child: pw.Opacity(
            opacity: 0.85,
            child: pw.Container(
              padding: pw.EdgeInsets.symmetric(horizontal: 1.6 * k * _mm, vertical: 1.0 * k * _mm),
              decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(1.2 * k * _mm)),
              child: pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                if (s.logo != null) ...[
                  pw.Image(pw.MemoryImage(s.logo!), height: 3.6 * k * _mm),
                  pw.SizedBox(width: 1.2 * k * _mm),
                ],
                pw.RichText(
                  text: pw.TextSpan(children: [
                    pw.TextSpan(text: 'Wano', style: st(6.5, color: _wmInk)),
                    pw.TextSpan(text: 'Maps', style: st(6.5, bold: true, color: _wmInk)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
        // grid labels inside the frame edges
        if (utm != null) ...[
          for (final (v, path) in utm.eastings) ...[
            if (edgeCrossing(path, 0, atY: true) case final x?) _gridLabel(m.x + x * m.w, m.y + 0.6 * k, '${utmLabel(v)} mE', k, top: true),
            if (edgeCrossing(path, 1, atY: true) case final x?) _gridLabel(m.x + x * m.w, m.bottom - 4.2 * k, '${utmLabel(v)} mE', k, top: true),
          ],
          for (final (v, path) in utm.northings) ...[
            if (edgeCrossing(path, 0, atY: false) case final y?) _gridLabel(m.x + 0.6 * k, m.y + y * m.h, '${utmLabel(v)} mN', k, left: true),
            if (edgeCrossing(path, 1, atY: false) case final y?) _gridLabel(m.right - 0.6 * k, m.y + y * m.h, '${utmLabel(v)} mN', k, right: true),
          ],
        ] else ...[
        for (final lon in lons) ...[
          _gridLabel(m.x + e.fraction(lon, e.centreLat).$1 * m.w, m.y + 0.6 * k, degreeLabel(lon, lat: false, step: step), k, top: true),
          _gridLabel(m.x + e.fraction(lon, e.centreLat).$1 * m.w, m.bottom - 4.2 * k, degreeLabel(lon, lat: false, step: step), k, top: true),
        ],
        for (final lat in lats) ...[
          _gridLabel(m.x + 0.6 * k, m.y + e.fraction(e.centreLon, lat).$2 * m.h, degreeLabel(lat, lat: true, step: stepLat), k, left: true),
          _gridLabel(m.right - 0.6 * k, m.y + e.fraction(e.centreLon, lat).$2 * m.h, degreeLabel(lat, lat: true, step: stepLat), k, right: true),
        ],
        ],
        at(l.panel, panel),
      ]);
    },
  ));
  return doc.save();
}

pw.Widget _vRule(double k) => pw.Container(
    width: 0.5 * k, margin: pw.EdgeInsets.symmetric(horizontal: 3.25 * k * _mm), color: _rule, height: 66 * k * _mm);

pw.Widget _gridLabel(double xMm, double yMm, String text, double k, {bool top = false, bool left = false, bool right = false}) {
  const w = 22.0;
  final label = pw.Container(
    padding: pw.EdgeInsets.symmetric(horizontal: 0.6 * k * _mm, vertical: 0.2 * k * _mm),
    color: const PdfColor(1, 1, 1, 0.85),
    child: pw.Text(pdfSafe(text), style: pw.TextStyle(fontSize: 6.5 * k, color: _ink)),
  );
  if (top) {
    return pw.Positioned(left: (xMm - w * k / 2) * _mm, top: yMm * _mm, child: pw.SizedBox(width: w * k * _mm, child: pw.Center(child: label)));
  }
  return pw.Positioned(
    left: (left ? xMm : xMm - w * k) * _mm,
    top: (yMm - 1.6 * k) * _mm,
    child: pw.SizedBox(
      width: w * k * _mm,
      child: pw.Align(alignment: left ? pw.Alignment.centerLeft : pw.Alignment.centerRight, child: label),
    ),
  );
}

pw.Widget _legendRow(LegendEntry e, double k, double widthMm,
    pw.Widget Function(String, double, {bool bold, PdfColor color, pw.TextAlign align}) txt) {
  final swatch = 5 * k * _mm;
  final c = PdfColor.fromInt(e.color);
  final pw.Widget? sym = switch (e.symbol) {
    LegendSymbol.point => pw.Container(
        width: swatch,
        height: swatch,
        alignment: pw.Alignment.center,
        child: pw.Container(
          width: swatch * 0.6,
          height: swatch * 0.6,
          decoration: pw.BoxDecoration(color: c, shape: pw.BoxShape.circle, border: pw.Border.all(color: PdfColors.white, width: 0.8 * k)),
        ),
      ),
    LegendSymbol.line => pw.Container(width: swatch, height: swatch, alignment: pw.Alignment.center, child: pw.Container(height: 1.6 * k, color: c)),
    LegendSymbol.fill => pw.Container(
        width: swatch,
        height: swatch * 0.7,
        decoration: pw.BoxDecoration(color: c, border: pw.Border.all(color: _ink, width: 0.4 * k)),
      ),
    _ => null,
  };
  // classes in two columns when there are many, one row each: a colour and what it means
  final twoCols = e.classes.length > 4 && widthMm > 60 * k;
  final classW = twoCols ? (widthMm - 3 * k) / 2 : widthMm;
  return pw.Padding(
    padding: pw.EdgeInsets.only(bottom: 2.4 * k * _mm),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        if (sym != null) ...[sym, pw.SizedBox(width: 1.6 * k * _mm)],
        pw.Expanded(child: txt(e.title, 7.2, bold: e.symbol == LegendSymbol.classes || e.symbol == LegendSymbol.none)),
      ]),
      if (e.classes.isNotEmpty) ...[
        pw.SizedBox(height: 1 * k * _mm),
        pw.Wrap(spacing: 3 * k * _mm, runSpacing: 0.6 * k * _mm, children: [
          for (final (label, color) in e.classes)
            pw.SizedBox(
              width: classW * _mm,
              child: pw.Row(children: [
                pw.Container(
                  width: 4.5 * k * _mm,
                  height: 2.8 * k * _mm,
                  decoration: pw.BoxDecoration(color: PdfColor.fromInt(color), border: pw.Border.all(color: _rule, width: 0.3 * k)),
                ),
                pw.SizedBox(width: 1.4 * k * _mm),
                pw.Expanded(child: txt(label, 6.3)),
              ]),
            ),
        ]),
      ],
      if (e.note != null && e.note!.isNotEmpty) ...[
        pw.SizedBox(height: 0.8 * k * _mm),
        txt(e.note!, 5.9, color: _muted),
      ],
    ]),
  );
}
