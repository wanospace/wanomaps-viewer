/// Geotag data for marker photos: the stamp text and the EXIF GPS JPEG. Pure Dart (tests, isolates).
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../geo/geodesy.dart';
import '../geo/utm.dart';

/// What is printed on and written into a photo.
class GeoStamp {
  const GeoStamp({
    required this.lon,
    required this.lat,
    required this.time,
    required this.fromGps,
    this.accuracy,
    this.altitude,
    this.title = '',
    this.place,
    this.showAltitude = false,
  });

  final double lon, lat;
  final DateTime time; // local time of the shot
  final bool fromGps; // false = the marker's position (no fresh GPS fix)
  final double? accuracy, altitude; // m
  final String title; // marker name
  final String? place; // village, district, province (online lookup); null = unknown, line left out
  final bool showAltitude; // print the GPS altitude too (setting; it is always in the EXIF data)

  /// Lines drawn on the photo, top to bottom.
  List<String> lines({String Function(String) tr = _same}) {
    String two(int v) => v.toString().padLeft(2, '0');
    final t = time;
    final off = t.timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final zone = 'UTC$sign${off.inHours.abs()}${off.inMinutes.remainder(60) == 0 ? '' : ':${two(off.inMinutes.remainder(60).abs())}'}';
    // GPS accuracy and altitude go into the EXIF data only: the phone's ± estimate swings with the sky
    // view and reads as noise on the picture. A photo without a GPS fix still says so.
    final utm = 'UTM ${lonLatToUtm(lon, lat).format()}';
    return [
      if (title.isNotEmpty) title,
      '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} ($zone)',
      if (place != null && place!.trim().isNotEmpty) place!.trim(),
      '${formatPosition(lon, lat, 'dd')}  ·  ${formatPosition(lon, lat, 'dms')}',
      fromGps ? utm : '$utm  ·  ${tr('Marker position (no GPS fix)')}',
      if (showAltitude && fromGps && altitude != null) '${tr('Elevation')} ${altitude!.round()} m (GPS)',
    ];
  }
}

String _same(String s) => s;

/// EXIF degrees as three rationals (degrees, minutes, seconds with 1/1000 s).
List<img.Rational> dmsRationals(double value) {
  final v = value.abs();
  final d = v.floor();
  final mFull = (v - d) * 60;
  final m = mFull.floor();
  final s = ((mFull - m) * 60 * 1000).round();
  return [img.Rational(d, 1), img.Rational(m, 1), img.Rational(s, 1000)];
}

/// JPEG with EXIF date and GPS from raw RGBA pixels. Pure Dart, runs in an isolate.
Uint8List encodeGeoJpeg(Uint8List rgba, int width, int height, GeoStamp s, {int quality = 90}) {
  final image = img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
  final exif = img.ExifData();
  String two(int v) => v.toString().padLeft(2, '0');
  final t = s.time;
  final stamp = '${t.year}:${two(t.month)}:${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  exif.imageIfd.software = 'WanoMaps';
  exif.imageIfd['DateTime'] = img.IfdValueAscii(stamp);
  if (s.title.isNotEmpty) exif.imageIfd.imageDescription = s.title;
  exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(stamp);
  final gps = exif.gpsIfd;
  gps[0x0000] = img.IfdByteValue.list(Uint8List.fromList([2, 3, 0, 0])); // GPSVersionID 2.3
  gps[0x0001] = img.IfdValueAscii(s.lat < 0 ? 'S' : 'N');
  gps[0x0002] = img.IfdValueRational.list(dmsRationals(s.lat));
  gps[0x0003] = img.IfdValueAscii(s.lon < 0 ? 'W' : 'E');
  gps[0x0004] = img.IfdValueRational.list(dmsRationals(s.lon));
  if (s.altitude != null) {
    gps[0x0005] = img.IfdByteValue.list(Uint8List.fromList([s.altitude! < 0 ? 1 : 0]));
    gps[0x0006] = img.IfdValueRational((s.altitude!.abs() * 10).round(), 10);
  }
  final u = t.toUtc();
  gps[0x0007] = img.IfdValueRational.list([img.Rational(u.hour, 1), img.Rational(u.minute, 1), img.Rational(u.second, 1)]);
  gps[0x001D] = img.IfdValueAscii('${u.year}:${two(u.month)}:${two(u.day)}');
  if (s.accuracy != null) gps[0x001F] = img.IfdValueRational((s.accuracy! * 10).round(), 10); // GPSHPositioningError
  // GPSMapDatum
  gps[0x0012] = img.IfdValueAscii('WGS-84');
  image.exif = exif;
  return img.encodeJpg(image, quality: quality);
}

