import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:test/test.dart';
import 'package:wanomaps_viewer/userdata/geophoto_core.dart';

void main() {
  final stamp = GeoStamp(lon: 117.383083, lat: -0.743479, time: DateTime(2026, 12, 3, 18, 42, 10), fromGps: true, accuracy: 4.6, altitude: 37.2, title: 'Patok 12', place: 'Pelabuhan, Samarinda Kota, Samarinda, Kalimantan Timur');

  test('EXIF GPS is written as degree/minute/second rationals and reads back', () {
    final rgba = Uint8List(64 * 48 * 4)..fillRange(0, 64 * 48 * 4, 128);
    final jpg = encodeGeoJpeg(rgba, 64, 48, stamp);
    final exif = img.decodeJpgExif(jpg)!;
    final gps = exif.gpsIfd;
    double dms(int tag) {
      final v = gps[tag]!;
      return v.toDouble(0) + v.toDouble(1) / 60 + v.toDouble(2) / 3600;
    }
    expect(gps[0x0001].toString(), 'S');
    expect(dms(0x0002), closeTo(0.743479, 1e-6));
    expect(gps[0x0003].toString(), 'E');
    expect(dms(0x0004), closeTo(117.383083, 1e-6));
    expect(gps[0x0006]!.toDouble(), closeTo(37.2, 0.05));
    expect(exif.exifIfd['DateTimeOriginal'].toString(), '2026:12:03 18:42:10');
    if (Platform.environment['GEOPHOTO_OUT'] case final out?) File(out).writeAsBytesSync(jpg);
  });

  test('stamp text says where the position came from', () {
    final l = stamp.lines();
    expect(l.first, 'Patok 12');
    expect(l[2], 'Pelabuhan, Samarinda Kota, Samarinda, Kalimantan Timur');
    expect(l[3], contains('-0.743479'));
    expect(l.last, startsWith('UTM '));
    expect(l.join(), isNot(contains('±')), reason: 'accuracy is kept in EXIF, not printed');
    final noPlace = GeoStamp(lon: 117.38, lat: -0.74, time: DateTime(2026), fromGps: true);
    expect(noPlace.lines(), hasLength(3), reason: 'unknown place is left out, not guessed');
    final noFix = GeoStamp(lon: 117.38, lat: -0.74, time: DateTime(2026), fromGps: false);
    expect(noFix.lines().last, contains('Marker position (no GPS fix)'));
  });
}
