import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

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

/// Marker symbol in [color] with a white outline (readable on imagery and on street maps).
Future<Uint8List> userMarkerPng(String symbol, String color) {
  const s = 56.0; // 28 logical px at 2×
  final fill = Paint()..color = hexColor(color);
  final halo = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeJoin = StrokeJoin.round;
  final edge = Paint()
    ..color = const Color(0x99000000)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;
  return _png(s.toInt(), s.toInt(), (c) {
    final path = markerPath(symbol, s);
    c.drawPath(path, halo);
    c.drawPath(path, fill);
    c.drawPath(path, edge);
    if (symbol == 'pin') c.drawCircle(const Offset(s / 2, s * 0.36), s * 0.11, Paint()..color = Colors.white);
  });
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
  const s = 72.0;
  return _png(s.toInt(), s.toInt(), (c) {
    final p = Path()
      ..moveTo(s / 2, 4)
      ..lineTo(s / 2 + 11, s / 2 - 8)
      ..lineTo(s / 2, s / 2 - 14)
      ..lineTo(s / 2 - 11, s / 2 - 8)
      ..close();
    c.drawPath(p, Paint()..color = const Color(0xFF1E88E5));
    c.drawPath(
        p,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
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
    final path = markerPath(symbol, size.width);
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width / 12);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0x66000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8);
  }

  @override
  bool shouldRepaint(_SymbolPainter o) => o.symbol != symbol || o.color != color;
}
