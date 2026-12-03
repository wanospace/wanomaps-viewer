import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../userdata/annotation.dart' show kMarkerIconIds;

/// Icons drawn on the phone (no image assets): user marker symbols and the GPS heading arrow.
/// Rendered at 2× so they stay sharp; registered on the map with `addImage` when first needed.

Color hexColor(String hex, [Color fallback = const Color(0xFFE53935)]) {
  final h = hex.replaceAll('#', '');
  final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  return v == null ? fallback : Color(v);
}

Future<Uint8List> _png(int w, int h, void Function(Canvas c) draw) async {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec));
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Signs drawn inside picture pins (ids from `kMarkerIconGroups`).
const kMarkerIcons = <String, IconData>{
  'home': Icons.home,
  'building': Icons.apartment,
  'office': Icons.business,
  'school': Icons.school,
  'hospital': Icons.local_hospital,
  'mosque': Icons.mosque,
  'church': Icons.church,
  'shop': Icons.storefront,
  'food': Icons.restaurant,
  'fuel': Icons.local_gas_station,
  'parking': Icons.local_parking,
  'toilet': Icons.wc,
  'camp': Icons.cabin,
  'tree': Icons.park,
  'forest': Icons.forest,
  'grass': Icons.grass,
  'farm': Icons.agriculture,
  'water': Icons.water_drop,
  'river': Icons.waves,
  'peak': Icons.landscape,
  'animal': Icons.pets,
  'fire': Icons.local_fire_department,
  'flood': Icons.flood,
  'car': Icons.directions_car,
  'truck': Icons.local_shipping,
  'boat': Icons.directions_boat,
  'plane': Icons.flight,
  'road': Icons.add_road,
  'trail': Icons.hiking,
  'gate': Icons.fence,
  'warning': Icons.warning,
  'danger': Icons.do_not_disturb_on,
  'info': Icons.info,
  'question': Icons.help,
  'camera': Icons.photo_camera,
  'view': Icons.visibility,
  'survey': Icons.my_location,
  'tools': Icons.construction,
  'power': Icons.bolt,
  'tower': Icons.cell_tower,
  'security': Icons.local_police,
  'medical': Icons.medical_services,
  'people': Icons.groups,
  'trash': Icons.delete,
  'check': Icons.check_circle,
  'cross': Icons.cancel,
};

bool isIconSymbol(String symbol) => kMarkerIconIds.contains(symbol) && kMarkerIcons.containsKey(symbol);

/// Marker symbol in [color] with a white outline (readable on imagery and on street maps).
/// Picture symbols are a larger pin with the sign inside.
Future<Uint8List> userMarkerPng(String symbol, String color) {
  final icon = isIconSymbol(symbol);
  final w = icon ? 64.0 : 56.0, h = icon ? 78.0 : 56.0; // 32×39 / 28×28 logical px at 2×
  return _png(w.toInt(), h.toInt(), (c) => paintMarker(c, symbol, hexColor(color), w));
}

/// Draws a marker [symbol] [width] px wide at the canvas origin (picture pins are 1.22 × taller).
void paintMarker(Canvas c, String symbol, Color color, double width, {double halo = 5}) {
  final fill = Paint()..color = color;
  final ring = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = halo
    ..strokeJoin = StrokeJoin.round;
  final edge = Paint()
    ..color = const Color(0x99000000)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width / 46;
  if (isIconSymbol(symbol)) {
    final s = width, h = s * 1.22;
    final cx = s / 2, r = s * 0.42, cy = r + halo / 2 + 1;
    final path = Path()
      ..moveTo(cx, h - halo / 2 - 1)
      ..cubicTo(cx - r * 0.35, h - r * 0.9, cx - r, cy + r * 0.75, cx - r, cy)
      ..arcToPoint(Offset(cx + r, cy), radius: Radius.circular(r))
      ..cubicTo(cx + r, cy + r * 0.75, cx + r * 0.35, h - r * 0.9, cx, h - halo / 2 - 1)
      ..close();
    c.drawPath(path, ring);
    c.drawPath(path, fill);
    c.drawPath(path, edge);
    final glyph = kMarkerIcons[symbol]!;
    final light = color.computeLuminance() > 0.6; // white/yellow pins get a dark sign
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(glyph.codePoint),
        style: TextStyle(fontFamily: glyph.fontFamily, package: glyph.fontPackage, fontSize: r * 1.45,
            color: light ? const Color(0xFF212121) : Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(cx - tp.width / 2, cy - tp.height / 2));
    return;
  }
  final s = width;
  final path = markerPath(symbol, s);
  c.drawPath(path, ring);
  c.drawPath(path, fill);
  c.drawPath(path, edge);
  if (symbol == 'pin') c.drawCircle(Offset(s / 2, s * 0.36), s * 0.11, Paint()..color = Colors.white);
}

Path markerPath(String symbol, double s) {
  final c = s / 2, r = s * 0.36;
  final p = Path();
  switch (symbol) {
    case 'pin': // tip at the bottom centre (icon-anchor bottom)
      p
        ..moveTo(c, s - 3)
        ..cubicTo(c - r * 0.5, s * 0.66, c - r, s * 0.55, c - r, s * 0.36)
        ..arcToPoint(Offset(c + r, s * 0.36), radius: Radius.circular(r))
        ..cubicTo(c + r, s * 0.55, c + r * 0.5, s * 0.66, c, s - 3)
        ..close();
    case 'flag': // pole foot at the bottom centre
      p
        ..addRect(Rect.fromLTWH(c - 2, s * 0.12, 4, s * 0.84))
        ..addPolygon([Offset(c + 2, s * 0.12), Offset(c + r * 1.3, s * 0.27), Offset(c + 2, s * 0.42)], true);
    case 'circle':
      p.addOval(Rect.fromCircle(center: Offset(c, c), radius: r * 0.85));
    case 'square':
      p.addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(c, c), width: r * 1.6, height: r * 1.6), const Radius.circular(3)));
    case 'triangle':
      p.addPolygon([Offset(c, c - r), Offset(c + r, c + r * 0.75), Offset(c - r, c + r * 0.75)], true);
    case 'diamond':
      p.addPolygon([Offset(c, c - r), Offset(c + r * 0.8, c), Offset(c, c + r), Offset(c - r * 0.8, c)], true);
    case 'star':
      p.addPolygon([
        for (var i = 0; i < 10; i++)
          Offset(c + (i.isEven ? r : r * 0.45) * math.sin(i * math.pi / 5), c - (i.isEven ? r : r * 0.45) * math.cos(i * math.pi / 5))
      ], true);
    default:
      p.addOval(Rect.fromCircle(center: Offset(c, c), radius: r * 0.85));
  }
  return p;
}

/// Heading arrow drawn around the GPS dot (points up = north before rotation).
Future<Uint8List> gpsArrowPng() {
  // sized against the GPS dot (radius 7 + 3 px ring): the triangle's base tucks under the ring and
  // its tip stands well clear of it, so the direction is readable at a glance
  const s = 132.0;
  return _png(s.toInt(), s.toInt(), (c) {
    final p = Path()
      ..moveTo(s / 2, 6)
      ..lineTo(s / 2 + 21, s / 2 - 20)
      ..lineTo(s / 2 - 21, s / 2 - 20)
      ..close();
    c.drawPath(p, Paint()..color = const Color(0xFF1E88E5));
    c.drawPath(
        p,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
  });
}

/// Small preview widget of a marker symbol (forms, lists).
class MarkerSymbolIcon extends StatelessWidget {
  const MarkerSymbolIcon({super.key, required this.symbol, required this.color, this.size = 24});
  final String symbol, color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SymbolPainter(symbol, hexColor(color)));
}

class _SymbolPainter extends CustomPainter {
  _SymbolPainter(this.symbol, this.color);
  final String symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (isIconSymbol(symbol)) {
      // picture pin scaled to fit the square
      final w = size.height / 1.22;
      canvas.save();
      canvas.translate((size.width - w) / 2, 0);
      paintMarker(canvas, symbol, color, w, halo: size.width / 12);
      canvas.restore();
      return;
    }
    paintMarker(canvas, symbol, color, size.width, halo: size.width / 12);
  }

  @override
  bool shouldRepaint(_SymbolPainter o) => o.symbol != symbol || o.color != color;
}
