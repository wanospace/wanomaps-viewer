/// Open and validate a `.wmp` archive (spec §1, §11) and extract assets safely. Pure Dart.
///
/// Mirrors the Builder's reference reader (`formats/wmp_reader.py`). Never throws for bad input
/// after construction: problems are returned as [WmpIssue]s.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'wmp_issue.dart';
import 'wmp_manifest.dart';
import 'wmp_version.dart';

class WmpArchive {
  WmpArchive._(this.path, this._input, this._archive, this.manifest, this.styles, this.issues);

  final String path;
  final InputFileStream _input;
  final Archive _archive;
  final WmpManifest manifest;
  final Map<String, dynamic> styles;
  final List<WmpIssue> issues;

  bool get ok => !issues.any((i) => i.isError);

  /// Open + validate. Throws [WmpException] only if the file is not a WMP package at all.
  static WmpArchive open(String path) {
    final file = File(path);
    if (!file.existsSync()) throw WmpException('File not found: $path');
    _checkMimetypeHeader(file);
    final input = InputFileStream(path);
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } catch (e) {
      input.closeSync();
      throw WmpException('Not a readable ZIP archive: $e');
    }
    final issues = <WmpIssue>[];
    final entries = <String>{};
    for (final f in archive) {
      if (!f.isFile) continue;
      if (!isSafeEntryPath(f.name)) {
        issues.add(WmpIssue(WmpSeverity.error, 'package.unsafe_entry', 'Unsafe archive entry: ${f.name}'));
      }
      entries.add(f.name);
    }
    final manifestFile = archive.findFile('manifest.json');
    if (manifestFile == null) {
      input.closeSync();
      throw WmpException('manifest.json is missing — not a WanoMaps package.');
    }
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(manifestFile.content as List<int>)) as Map<String, dynamic>;
    } catch (e) {
      input.closeSync();
      throw WmpException('manifest.json is not valid JSON: $e');
    }
    final (manifest, manifestIssues) = WmpManifest.parse(json, archiveEntries: entries.difference({'mimetype'}));
    issues.addAll(manifestIssues);

    // declared sizes
    for (final asset in manifest.assets) {
      final f = archive.findFile(asset.path);
      if (f != null && f.size != asset.size) {
        issues.add(WmpIssue(WmpSeverity.error, 'package.size_mismatch', '${asset.path}: size differs from manifest'));
      }
    }
    Map<String, dynamic> styles = const {};
    final stylesFile = archive.findFile('styles/styles.json');
    if (stylesFile != null) {
      try {
        styles = jsonDecode(utf8.decode(stylesFile.content as List<int>)) as Map<String, dynamic>;
      } catch (e) {
        issues.add(WmpIssue(WmpSeverity.error, 'styles.unreadable', 'styles.json is not valid JSON: $e'));
      }
    } else if (manifest.layers.any((l) => l.styleId != null)) {
      issues.add(const WmpIssue(WmpSeverity.error, 'styles.missing', 'Layers reference styles but styles.json is missing'));
    }
    return WmpArchive._(path, input, archive, manifest, styles, issues);
  }

  /// Spec §1.2: the first entry must be `mimetype`, stored, with the exact WMP media type.
  /// Checked on the raw local-file header so it does not depend on the ZIP library.
  static void _checkMimetypeHeader(File file) {
    final raf = file.openSync();
    try {
      final head = raf.readSync(30 + 8 + kWmpMimetype.length);
      if (head.length < 30 || head[0] != 0x50 || head[1] != 0x4B || head[2] != 3 || head[3] != 4) {
        throw WmpException('Not a ZIP archive.');
      }
      final bd = ByteData.sublistView(Uint8List.fromList(head));
      final method = bd.getUint16(8, Endian.little);
      final nameLen = bd.getUint16(26, Endian.little);
      final extraLen = bd.getUint16(28, Endian.little);
      final name = String.fromCharCodes(head.sublist(30, 30 + nameLen));
      if (name != 'mimetype') throw WmpException("First archive entry must be 'mimetype' — not a WanoMaps package.");
      if (method != 0) throw WmpException("'mimetype' must be stored uncompressed.");
      raf.setPositionSync(30 + nameLen + extraLen);
      final value = String.fromCharCodes(raf.readSync(kWmpMimetype.length));
      if (value != kWmpMimetype) throw WmpException('Wrong mimetype — not a WanoMaps project package.');
    } finally {
      raf.closeSync();
    }
  }

  bool has(String entry) => _archive.findFile(entry) != null;

  List<int>? readBytes(String entry) => _archive.findFile(entry)?.content as List<int>?;

  /// Extract one asset to [directory] (the name is re-validated: no zip-slip) and verify its
  /// SHA-256 against the manifest. Returns the extracted file path.
  Future<String> extract(String entry, String directory, {bool verify = true}) async {
    if (!isSafeEntryPath(entry)) throw WmpException('Unsafe entry name: $entry');
    final f = _archive.findFile(entry);
    if (f == null) throw WmpException('Entry not found in package: $entry');
    final target = p.joinAll([directory, ...entry.split('/')]);
    Directory(p.dirname(target)).createSync(recursive: true);
    final out = OutputFileStream(target);
    try {
      f.writeContent(out);
    } finally {
      out.closeSync();
    }
    if (verify) {
      final asset = manifest.assets.where((a) => a.path == entry).firstOrNull;
      if (asset != null && asset.sha256.isNotEmpty) {
        final digest = await sha256.bind(File(target).openRead()).first;
        if (digest.toString() != asset.sha256) {
          File(target).deleteSync();
          throw WmpException('$entry: SHA-256 checksum mismatch (corrupt package).');
        }
      }
    }
    return target;
  }

  void close() => _input.closeSync();
}
