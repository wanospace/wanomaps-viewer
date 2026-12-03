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
    required this.note,
    required this.credits,
    this.creator = 'WanoMaps',
  });

  final PrintLayout layout;
  final PrintExtent extent;
  final Uint8List mapImage; // PNG or JPEG covering exactly [extent], north up
  final String title, subtitle, legendTitle, infoTitle, northLabel, note, credits, creator;
  final List<LegendEntry> legend;
  final List<String> info; // lines; "Label: value" lines get a bold label
}

const _mm = PdfPageFormat.mm;
const _ink = PdfColor.fromInt(0xFF1F2933);
const _muted = PdfColor.fromInt(0xFF52606D);
const _rule = PdfColor.fromInt(0xFF9AA5B1);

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
  pw.TextStyle st(double size, {bool bold = false, PdfColor color = _ink}) =>
      pw.TextStyle(fontSize: size * k, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color, lineSpacing: 1.2 * k);
  pw.Widget txt(String t, double size, {bool bold = false, PdfColor color = _ink, pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Text(pdfSafe(t), style: st(size, bold: bold, color: color), textAlign: align);

  final e = s.extent;
  final step = gridInterval(e.east - e.west, target: l.landscape ? 6 : 5);
  final stepLat = gridInterval(e.north - e.south, target: l.landscape ? 5 : 6);
  final lons = gridValues(e.west, e.east, step), lats = gridValues(e.south, e.north, stepLat);
  final gpm = groundPerMm(e, l.map.w);
  final bar = scaleBarFor(gpm, l.scaleBar.w - 14 * k);

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(l.width * _mm, l.height * _mm),
    margin: pw.EdgeInsets.zero,
    build: (ctx) {
      ctx.page.params['/VP'] = PdfArray([geoViewport(l.map, l.height, e)]);
      final m = l.map;
      return pw.Stack(children: [
        // neat line round the sheet
        pw.Positioned(
          left: 5 * k * _mm,
          top: 4 * k * _mm,
          child: pw.Container(
            width: (l.width - 10 * k) * _mm,
            height: (l.height - 8 * k) * _mm,
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _ink, width: 0.8 * k)),
          ),
        ),
        at(l.title, txt(s.title, 20, bold: true)),
        at(l.subtitle, txt(s.subtitle, 9.5, color: _muted)),
        // the map, its grid and frame
        at(m, pw.Image(image, fit: pw.BoxFit.fill)),
        at(m, pw.CustomPaint(painter: (g, size) {
          g.setStrokeColor(const PdfColor(1, 1, 1, 0.9));
          g.setLineWidth(0.9 * k);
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
          g.strokePath();
          g.setStrokeColor(const PdfColor(0.2, 0.2, 0.2, 0.75));
          g.setLineWidth(0.35 * k);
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
          g.strokePath();
          g.setStrokeColor(_ink);
          g.setLineWidth(1.0 * k);
          g.drawRect(0, 0, size.x, size.y);
          g.strokePath();
        })),
        // grid labels inside the frame edges
        for (final lon in lons) ...[
          _gridLabel(m.x + e.fraction(lon, e.centreLat).$1 * m.w, m.y + 0.6 * k, degreeLabel(lon, lat: false, step: step), k, top: true),
          _gridLabel(m.x + e.fraction(lon, e.centreLat).$1 * m.w, m.bottom - 4.2 * k, degreeLabel(lon, lat: false, step: step), k, top: true),
        ],
        for (final lat in lats) ...[
          _gridLabel(m.x + 0.6 * k, m.y + e.fraction(e.centreLon, lat).$2 * m.h, degreeLabel(lat, lat: true, step: stepLat), k, left: true),
          _gridLabel(m.right - 0.6 * k, m.y + e.fraction(e.centreLon, lat).$2 * m.h, degreeLabel(lat, lat: true, step: stepLat), k, right: true),
        ],
        // north arrow
        at(l.north, pw.Column(children: [
          pw.SizedBox(
            width: l.north.w * _mm,
            height: (l.north.h - 6 * k) * _mm,
            child: pw.CustomPaint(painter: (g, size) {
              final cx = size.x / 2, top = size.y, bottom = 0.0, w = size.y * 0.32;
              g.setFillColor(_ink);
              g.moveTo(cx, top);
              g.lineTo(cx - w / 2, bottom);
              g.lineTo(cx, bottom + size.y * 0.22);
              g.closePath();
              g.fillPath();
              g.setFillColor(PdfColors.white);
              g.setStrokeColor(_ink);
              g.setLineWidth(0.6 * k);
              g.moveTo(cx, top);
              g.lineTo(cx + w / 2, bottom);
              g.lineTo(cx, bottom + size.y * 0.22);
              g.closePath();
              g.fillAndStrokePath();
            }),
          ),
          pw.SizedBox(height: 1 * k * _mm),
          txt(s.northLabel, 9, bold: true, align: pw.TextAlign.center),
        ])),
        // legend
        at(l.legend, pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          txt(s.legendTitle, 10.5, bold: true),
          pw.SizedBox(height: 1.2 * k * _mm),
          pw.Container(height: 0.5 * k, color: _rule),
          pw.SizedBox(height: 2 * k * _mm),
          pw.Wrap(spacing: 3 * k * _mm, children: [
            for (final entry in s.legend)
              pw.SizedBox(
                width: (l.landscape ? l.legend.w : (l.legend.w - 3 * k) / 2) * _mm,
                child: _legendRow(entry, l.legend.w, k, txt),
              ),
          ]),
        ])),
        // map information
        at(l.info, pw.Container(
          padding: pw.EdgeInsets.all(2.5 * k * _mm),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _rule, width: 0.6 * k)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            txt(s.infoTitle, 10.5, bold: true),
            pw.SizedBox(height: 1.5 * k * _mm),
            for (final line in s.info) _infoLine(line, st),
          ]),
        )),
        // scale bar
        at(l.scaleBar, pw.CustomPaint(painter: (g, size) {
          final w = bar.mm * _mm, h = 2.2 * k * _mm, y = size.y - 7.2 * k * _mm, x = 1.5 * k * _mm;
          for (var i = 0; i < 4; i++) {
            g.setFillColor(i.isEven ? _ink : PdfColors.white);
            g.drawRect(x + w * i / 4, y, w / 4, h);
            g.fillPath();
          }
          g.setStrokeColor(_ink);
          g.setLineWidth(0.5 * k);
          g.drawRect(x, y, w, h);
          g.strokePath();
        })),
        for (final (f, label) in [
          (0.0, '0'),
          (0.5, distanceLabel(bar.metres / 2, km: bar.km)),
          (1.0, distanceLabel(bar.metres, km: bar.km)),
        ])
          pw.Positioned(
            left: (l.scaleBar.x + 1.5 * k + bar.mm * f) * _mm - 15 * _mm,
            top: (l.scaleBar.y + 7.6 * k) * _mm,
            child: pw.SizedBox(width: 30 * _mm, child: txt(label, 7, align: pw.TextAlign.center)),
          ),
        at(MmRect(l.scaleBar.x, l.scaleBar.y, l.scaleBar.w + 20 * k, 4 * k), txt(scaleText(gpm * 1000), 9, bold: true)),
        at(l.note, txt(s.note, 7.5, color: _muted, align: pw.TextAlign.center)),
        at(l.credits, txt(s.credits, 6, color: _muted)),
      ]);
    },
  ));
  return doc.save();
}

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

pw.Widget _infoLine(String line, pw.TextStyle Function(double, {bool bold, PdfColor color}) st) {
  final i = line.indexOf(': ');
  if (i <= 0 || i > 28) {
    return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: pw.Text(pdfSafe(line), style: st(7.5)));
  }
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.RichText(
      text: pw.TextSpan(children: [
        pw.TextSpan(text: pdfSafe(line.substring(0, i + 1)), style: st(7.5, bold: true)),
        pw.TextSpan(text: pdfSafe(line.substring(i + 1)), style: st(7.5)),
      ]),
    ),
  );
}

pw.Widget _legendRow(LegendEntry e, double widthMm, double k,
    pw.Widget Function(String, double, {bool bold, PdfColor color, pw.TextAlign align}) txt) {
  final swatch = 6 * k * _mm;
  final c = PdfColor.fromInt(e.color);
  final pw.Widget? sym = switch (e.symbol) {
    LegendSymbol.point => pw.Container(
        width: swatch,
        height: swatch,
        alignment: pw.Alignment.center,
        child: pw.Container(
          width: swatch * 0.55,
          height: swatch * 0.55,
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
  return pw.Padding(
    padding: pw.EdgeInsets.only(bottom: 2.2 * k * _mm),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        if (sym != null) ...[sym, pw.SizedBox(width: 1.8 * k * _mm)],
        pw.Expanded(child: txt(e.title, 8, bold: e.symbol == LegendSymbol.classes || e.symbol == LegendSymbol.none)),
      ]),
      if (e.classes.isNotEmpty) ...[
        pw.SizedBox(height: 1 * k * _mm),
        if (e.classes.length <= 10 && e.classes.any((x) => x.$1.length > 6))
          // named classes: one row each
          for (final (label, color) in e.classes)
            pw.Padding(
              padding: pw.EdgeInsets.only(bottom: 0.6 * k * _mm),
              child: pw.Row(children: [
                pw.Container(
                  width: 4.5 * k * _mm,
                  height: 3 * k * _mm,
                  decoration: pw.BoxDecoration(color: PdfColor.fromInt(color), border: pw.Border.all(color: _rule, width: 0.3 * k)),
                ),
                pw.SizedBox(width: 1.5 * k * _mm),
                pw.Expanded(child: txt(label, 6.8)),
              ]),
            )
        else ...[
          // ramps: one bar, breaks under it
          pw.Row(children: [
            for (final (_, color) in e.classes) pw.Expanded(child: pw.Container(height: 3 * k * _mm, color: PdfColor.fromInt(color))),
          ]),
          pw.SizedBox(height: 0.5 * k * _mm),
          pw.Row(children: [
            for (final (label, _) in e.classes) pw.Expanded(child: txt(label, 5.6, align: pw.TextAlign.center)),
          ]),
        ],
      ],
      if (e.note != null && e.note!.isNotEmpty) ...[
        pw.SizedBox(height: 0.6 * k * _mm),
        txt(e.note!, 6.3, color: _muted),
      ],
    ]),
  );
}
