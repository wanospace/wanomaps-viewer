/// Photos for markers: taken with the phone camera, stamped with date, coordinates and source on
/// the picture itself (like a timestamp camera) and geotagged in the JPEG's EXIF GPS block, so
/// gallery and GIS apps place them on a map.
///
/// The position written is the phone's GPS fix when a fresh one exists (where the photo was taken);
/// otherwise the marker's position, and the stamp says so — a photo is never labelled with a GPS
/// position it does not have.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'geophoto_core.dart';

export 'geophoto_core.dart';

/// Draws the stamp onto the camera photo and returns the geotagged JPEG.
/// [lines] are drawn bottom-left on a card in the app's colours, sized to the photo.
Future<Uint8List> stampPhoto(Uint8List cameraJpeg, GeoStamp stamp, List<String> lines) async {
  final codec = await ui.instantiateImageCodec(cameraJpeg); // applies the camera's EXIF orientation
  final frame = await codec.getNextFrame();
  final photo = frame.image;
  final w = photo.width, h = photo.height;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawImage(photo, Offset.zero, Paint());
  // App look: a forest-green card bottom left with a gold edge, the gold WANOMAPS kicker, the title in
  // bold, then date, place and coordinates in ivory (app font, figures aligned).
  final fs = (w < h ? w : h) / 32; // readable on a phone screen and in a report
  final pad = fs * 0.9, margin = fs * 0.8, bar = fs * 0.28;
  const ivory = Color(0xFFF3F1E8), gold = Color(0xFFC6A45A), forest = Color(0xFF173D2B);
  TextPainter line(String text, {double size = 1, FontWeight weight = FontWeight.w500, Color color = ivory, double spacing = 0}) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
              color: color,
              fontSize: fs * size,
              fontWeight: weight,
              letterSpacing: fs * spacing,
              height: 1.25,
              fontFeatures: const [ui.FontFeature.tabularFigures()]),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 2,
      )..layout(maxWidth: w - (margin + pad) * 2 - bar);
  final painters = [
    line('WANOMAPS', size: 0.72, weight: FontWeight.w700, color: gold, spacing: 0.16),
    for (final (i, text) in lines.indexed)
      i == 0 && stamp.title.isNotEmpty
          ? line(text, size: 1.18, weight: FontWeight.w700, color: Colors.white)
          : line(text, color: i <= (stamp.title.isNotEmpty ? 1 : 0) ? Colors.white : ivory.withValues(alpha: 0.88)),
  ];
  final gap = fs * 0.22;
  final textH = painters.fold<double>(0, (a, p) => a + p.height) + gap * (painters.length - 1);
  final textW = painters.fold<double>(0, (a, p) => p.width > a ? p.width : a);
  final card = Rect.fromLTWH(margin, h - margin - textH - pad * 2, textW + pad * 2 + bar, textH + pad * 2);
  final r = Radius.circular(fs * 0.7);
  c.drawRRect(RRect.fromRectAndRadius(card, r), Paint()..color = forest.withValues(alpha: 0.80));
  c.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(card.left, card.top, bar, card.height), topLeft: r, bottomLeft: r), Paint()..color = gold);
  var y = card.top + pad;
  for (final p in painters) {
    p.paint(c, Offset(card.left + bar + pad, y));
    y += p.height + gap;
  }
  final out = await rec.endRecording().toImage(w, h);
  final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  photo.dispose();
  out.dispose();
  final rgba = data!.buffer.asUint8List();
  return Isolate.run(() => encodeGeoJpeg(rgba, w, h, stamp));
}

/// Saves [jpeg] as `<dir>/<name>.jpg` (directory created when needed; `<name>_2.jpg`… when taken),
/// so two photos in the same second never overwrite each other. Returns the path.
Future<String> savePhoto(String dir, String name, Uint8List jpeg) async {
  await Directory(dir).create(recursive: true);
  var f = File('$dir${Platform.pathSeparator}$name.jpg');
  for (var i = 2; f.existsSync(); i++) {
    f = File('$dir${Platform.pathSeparator}${name}_$i.jpg');
  }
  await f.writeAsBytes(jpeg, flush: true);
  return f.path;
}
