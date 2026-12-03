import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/connectors/chirps.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/intel/tiff_lite.dart';

/// Reference TIFF LZW encoder (MSB-first, early change), only for the round trip.
Uint8List lzwEncode(Uint8List input) {
  final out = <int>[];
  var acc = 0, nAcc = 0;
  void put(int code, int width) {
    acc = (acc << width) | code;
    nAcc += width;
    while (nAcc >= 8) {
      out.add((acc >> (nAcc - 8)) & 0xFF);
      nAcc -= 8;
    }
    acc &= (1 << nAcc) - 1;
  }

  var dict = <String, int>{};
  var next = 258, width = 9;
  void reset() {
    dict = {for (var i = 0; i < 256; i++) String.fromCharCode(i): i};
    next = 258;
    width = 9;
  }

  reset();
  put(256, width);
  var w = '';
  for (final b in input) {
    final wc = w + String.fromCharCode(b);
    if (dict.containsKey(wc)) {
      w = wc;
      continue;
    }
    put(dict[w]!, width);
    dict[wc] = next++;
    if (next + 1 > (1 << width) && width < 12) width++; // decoder switches one code early
    if (next >= 4094) {
      put(256, width);
      reset();
    }
    w = String.fromCharCode(b);
  }
  if (w.isNotEmpty) put(dict[w]!, width);
  put(257, width);
  if (nAcc > 0) out.add((acc << (8 - nAcc)) & 0xFF);
  return Uint8List.fromList(out);
}

void main() {
  group('LZW', () {
    test('round trip of repetitive and random bytes', () {
      final r = math.Random(7);
      for (final data in [
        Uint8List.fromList(List.filled(5000, 65)),
        Uint8List.fromList([for (var i = 0; i < 20000; i++) r.nextInt(256)]),
        Uint8List.fromList([for (var i = 0; i < 30000; i++) (i ~/ 7) % 13]),
      ]) {
        expect(lzwDecode(lzwEncode(data), expectedLength: data.length), data);
      }
    });

    test('float32 values survive', () {
      final f = Float32List.fromList([0, 38.25, 250.75, -9999, 1076.5]);
      final bytes = f.buffer.asUint8List();
      expect(float32s(lzwDecode(lzwEncode(bytes), expectedLength: bytes.length)), f);
    });

    test('wrong length is an error, not silent garbage', () {
      final data = Uint8List.fromList(List.filled(100, 1));
      expect(() => lzwDecode(lzwEncode(data), expectedLength: 99), throwsA(isA<TiffException>()));
    });
  });

  group('TIFF directory', () {
    test('reads inline and out-of-line integer tags', () {
      // header + IFD at 8 with: width 7200 (SHORT), tile offsets (2 LONGs at offset 50)
      final b = ByteData(64);
      b.setUint8(0, 0x49);
      b.setUint8(1, 0x49);
      b.setUint16(2, 42, Endian.little);
      b.setUint32(4, 8, Endian.little);
      b.setUint16(8, 2, Endian.little);
      void entry(int at, int tag, int type, int count, int value) {
        b.setUint16(at, tag, Endian.little);
        b.setUint16(at + 2, type, Endian.little);
        b.setUint32(at + 4, count, Endian.little);
        b.setUint32(at + 8, value, Endian.little);
      }

      entry(10, 256, 3, 1, 7200);
      entry(22, 324, 4, 2, 50);
      b.setUint32(50, 123456, Endian.little);
      b.setUint32(54, 789, Endian.little);
      final bytes = b.buffer.asUint8List();
      final ifd = readIfd(bytes, firstIfdOffset(bytes));
      expect(tiffInt(ifd, 256, bytes), 7200);
      expect(tiffInts(ifd[324]!, bytes), [123456, 789]);
      expect(() => tiffInt(ifd, 999, bytes), throwsA(isA<TiffException>()));
    });

    test('big-endian files are refused', () {
      expect(() => firstIfdOffset(Uint8List.fromList([0x4D, 0x4D, 0, 42, 0, 0, 0, 8])), throwsA(isA<TiffException>()));
    });
  });

  group('CHIRPS', () {
    test('Kalimantan fits in one 512-pixel tile of the global file', () {
      const k = AreaOfInterest.kalimantan;
      final w = chirpsWindow(k.west, k.south, k.east, k.north, 60);
      expect(w.c0 ~/ 512, (w.c1 - 1) ~/ 512);
      expect(w.r0 ~/ 512, (w.r1 - 1) ~/ 512);
      expect(w.c0, 5760);
      expect(w.r0, 1050);
    });

    test('months: option, previous month across the year', () {
      expect(chirpsMonthOption({'chirps.month': '2026-10'}), (2026, 10));
      expect(chirpsMonthOption({'chirps.month': '2026-13'}), isNull);
      expect(chirpsMonthOption(const {}), isNull);
      expect(monthBefore(2026, 1), (2025, 12));
      expect(monthBefore(2026, 12, 24), (2024, 12));
      expect(chirpsUrl(2026, 3), endsWith('/chirps-v3.0.2026.03.cog'));
      expect(chpClimUrl(10), endsWith('/CHPclim2.90-90.10.tif'));
    });

    test('colour classes', () {
      expect(classColor(kChirpsTotalLegend, 0), kChirpsTotalLegend.first.$3);
      expect(classColor(kChirpsTotalLegend, 120), 0xFFF6E8C3);
      expect(classColor(kChirpsTotalLegend, 5000), kChirpsTotalLegend.last.$3);
      expect(classColor(kChirpsPercentLegend, 100), 0xFFF7F7F7);
      expect(classColor(kChirpsPercentLegend, 23), kChirpsPercentLegend.first.$3);
    });

    test('no data stays transparent and is never read as 0', () {
      final g = RasterGrid(
        west: 117,
        north: 0,
        cell: 0.05,
        width: 2,
        height: 1,
        values: Float32List.fromList([38.2, double.nan]),
        normal: Float32List.fromList([166.7, double.nan]),
      );
      final png = img.decodePng(chirpsPng(g, percent: true))!;
      expect(png.getPixel(0, 0).a, 255);
      expect(png.getPixel(1, 0).a, 0);
      expect(g.valueAt(117.01, -0.01), closeTo(38.2, 0.01));
      expect(g.normalAt(117.01, -0.01), closeTo(166.7, 0.01));
      expect(g.valueAt(117.06, -0.01), isNull);
      expect(g.valueAt(116.9, -0.01), isNull); // outside
    });
  });
}
