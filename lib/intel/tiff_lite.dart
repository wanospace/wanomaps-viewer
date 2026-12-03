/// Just enough TIFF to read CHIRPS: classic little-endian TIFF directories, LZW-compressed float32
/// tiles or strips, no predictor. Pure Dart, so it runs in tests and isolates.
library;

import 'dart:typed_data';

/// One directory entry: tag type, count and either the inline value bytes or the offset of the data.
class TiffEntry {
  const TiffEntry(this.type, this.count, this.inline, this.offset);
  final int type, count;
  final Uint8List? inline; // values that fit in 4 bytes
  final int offset; // file offset of the values otherwise

  static const _size = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 16: 8};
  int get byteLength => (_size[type] ?? 1) * count;
}

class TiffException implements Exception {
  TiffException(this.message);
  final String message;
  @override
  String toString() => 'TIFF: $message';
}

/// File offset of the first directory (classic TIFF, little-endian only).
int firstIfdOffset(Uint8List head) {
  if (head.length < 8 || head[0] != 0x49 || head[1] != 0x49) throw TiffException('not a little-endian TIFF');
  final b = ByteData.sublistView(head);
  if (b.getUint16(2, Endian.little) != 42) throw TiffException('not a classic TIFF');
  return b.getUint32(4, Endian.little);
}

/// Reads the directory that starts at [at] inside [bytes] (which begins at file offset [base]).
Map<int, TiffEntry> readIfd(Uint8List bytes, int at, {int base = 0}) {
  final b = ByteData.sublistView(bytes);
  final p = at - base;
  if (p < 0 || p + 2 > bytes.length) throw TiffException('directory outside the bytes read');
  final n = b.getUint16(p, Endian.little);
  if (p + 2 + n * 12 > bytes.length) throw TiffException('directory cut off');
  final out = <int, TiffEntry>{};
  for (var i = 0; i < n; i++) {
    final e = p + 2 + i * 12;
    final tag = b.getUint16(e, Endian.little), type = b.getUint16(e + 2, Endian.little), count = b.getUint32(e + 4, Endian.little);
    final probe = TiffEntry(type, count, null, 0);
    out[tag] = probe.byteLength <= 4
        ? TiffEntry(type, count, Uint8List.fromList(bytes.sublist(e + 8, e + 12)), 0)
        : TiffEntry(type, count, null, b.getUint32(e + 8, Endian.little));
  }
  return out;
}

/// Integer values of a SHORT/LONG entry. Out-of-line values must lie inside [bytes] (file offset [base]).
List<int> tiffInts(TiffEntry e, Uint8List bytes, {int base = 0}) {
  final src = e.inline ?? (e.offset - base >= 0 && e.offset - base + e.byteLength <= bytes.length
      ? Uint8List.sublistView(bytes, e.offset - base, e.offset - base + e.byteLength)
      : throw TiffException('values outside the bytes read'));
  final b = ByteData.sublistView(src);
  return switch (e.type) {
    3 => [for (var i = 0; i < e.count; i++) b.getUint16(i * 2, Endian.little)],
    4 => [for (var i = 0; i < e.count; i++) b.getUint32(i * 4, Endian.little)],
    _ => throw TiffException('tag type ${e.type} is not an integer type'),
  };
}

int tiffInt(Map<int, TiffEntry> ifd, int tag, Uint8List bytes, {int base = 0, int? orElse}) {
  final e = ifd[tag];
  if (e == null) return orElse ?? (throw TiffException('missing tag $tag'));
  return tiffInts(e, bytes, base: base).first;
}

/// TIFF LZW (MSB-first codes, 9–12 bits, early change). Returns the decoded bytes.
Uint8List lzwDecode(Uint8List data, {int? expectedLength}) {
  final out = BytesBuilder(copy: false);
  final buf = expectedLength != null ? Uint8List(expectedLength) : null;
  var outPos = 0;
  void emit(List<int> s) {
    if (buf != null) {
      final n = s.length;
      if (outPos + n > buf.length) throw TiffException('LZW data longer than expected');
      buf.setRange(outPos, outPos + n, s);
      outPos += n;
    } else {
      out.add(s);
    }
  }

  final table = List<Uint8List?>.filled(4096, null);
  for (var i = 0; i < 256; i++) {
    table[i] = Uint8List.fromList([i]);
  }
  var next = 258, width = 9, bitPos = 0;
  final nBits = data.length * 8;
  Uint8List? prev;
  while (bitPos + width <= nBits) {
    final byte = bitPos >> 3;
    final chunk = (data[byte] << 16) | ((byte + 1 < data.length ? data[byte + 1] : 0) << 8) | (byte + 2 < data.length ? data[byte + 2] : 0);
    final code = (chunk >> (24 - (bitPos & 7) - width)) & ((1 << width) - 1);
    bitPos += width;
    if (code == 256) {
      next = 258;
      width = 9;
      prev = null;
      continue;
    }
    if (code == 257) break;
    if (prev == null) {
      final e = table[code];
      if (e == null) throw TiffException('bad LZW code');
      emit(e);
      prev = e;
      continue;
    }
    final Uint8List entry;
    if (code < next) {
      entry = table[code]!;
      if (next < 4096) table[next++] = Uint8List(prev.length + 1)..setRange(0, prev.length, prev)..[prev.length] = entry[0];
    } else if (code == next) {
      entry = Uint8List(prev.length + 1)..setRange(0, prev.length, prev)..[prev.length] = prev[0];
      if (next < 4096) table[next++] = entry;
    } else {
      throw TiffException('bad LZW code');
    }
    emit(entry);
    prev = entry;
    if (next + 1 >= (1 << width) && width < 12) width++;
  }
  if (buf != null) {
    if (outPos != buf.length) throw TiffException('LZW data shorter than expected');
    return buf;
  }
  return out.takeBytes();
}

/// Little-endian float32 view of decoded bytes.
Float32List float32s(Uint8List bytes) {
  if (bytes.length % 4 != 0) throw TiffException('float data has a broken length');
  final copy = Uint8List.fromList(bytes); // aligned copy
  final b = ByteData.sublistView(copy);
  return Float32List.fromList([for (var i = 0; i < copy.length; i += 4) b.getFloat32(i, Endian.little)]);
}
