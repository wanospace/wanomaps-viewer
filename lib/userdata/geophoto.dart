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
/// [lines] are drawn bottom-left on a dark band, sized to the photo.
Future<Uint8List> stampPhoto(Uint8List cameraJpeg, GeoStamp stamp, List<String> lines) async {
  final codec = await ui.instantiateImageCodec(cameraJpeg); // applies the camera's EXIF orientation
  final frame = await codec.getNextFrame();
  final photo = frame.image;
  final w = photo.width, h = photo.height;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawImage(photo, Offset.zero, Paint());
  final fs = (w < h ? w : h) / 30; // readable on a phone screen and in a report
  final pad = fs * 0.7;
  final painters = [
    for (final (i, line) in lines.indexed)
      TextPainter(
        text: TextSpan(
          text: line,
          style: TextStyle(
            color: Colors.white,
            fontSize: i == 0 && stamp.title.isNotEmpty ? fs * 1.15 : fs,
            fontWeight: i == 0 && stamp.title.isNotEmpty ? FontWeight.w700 : FontWeight.w500,
            shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 2,
      )..layout(maxWidth: w - pad * 2),
  ];
  final textH = painters.fold<double>(0, (a, p) => a + p.height) + pad * (painters.length - 1) * 0.25;
  final bandH = textH + pad * 2;
  c.drawRect(Rect.fromLTWH(0, h - bandH, w.toDouble(), bandH), Paint()..color = const Color(0x99000000));
  var y = h - bandH + pad;
  for (final p in painters) {
    p.paint(c, Offset(pad, y));
    y += p.height + pad * 0.25;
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
