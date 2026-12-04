import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:wanomaps_viewer/projects/import_service.dart';
import 'package:wanomaps_viewer/wmp/gpkg_reader.dart';
import 'package:wanomaps_viewer/wmp/style_translator.dart';
import 'package:wanomaps_viewer/wmp/wmp_archive.dart';
import 'package:wanomaps_viewer/wmp/wmp_issue.dart';

final fixtures = p.join('test', 'fixtures');
final expected = jsonDecode(File(p.join(fixtures, 'expected.json')).readAsStringSync()) as Map<String, dynamic>;

/// The vectors fixture, re-zipped into [dir] with its manifest changed by [edit].
File rezipFixture(String dir, void Function(Map<String, dynamic> manifest) edit) {
  final src = ZipDecoder().decodeBytes(File(p.join(fixtures, 'vectors.wmp')).readAsBytesSync());
  final out = Archive();
  for (final f in src) {
    if (!f.isFile) continue;
    var bytes = f.content as List<int>;
    if (f.name == 'manifest.json') {
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      edit(m);
      bytes = utf8.encode(jsonEncode(m));
    }
    // the WMP spec wants `mimetype` first and stored
    out.addFile(f.name == 'mimetype' ? ArchiveFile.noCompress(f.name, bytes.length, bytes) : ArchiveFile.bytes(f.name, bytes));
  }
  return File(p.join(dir, 'edited_${DateTime.now().microsecondsSinceEpoch}.wmp'))..writeAsBytesSync(ZipEncoder().encode(out));
}

void main() {
  late Directory library;
  setUp(() => library = Directory.systemTemp.createTempSync('wmp_lib_'));
  tearDown(() => library.deleteSync(recursive: true));

  test('archive validation of Builder fixtures', () {
    for (final name in ['vectors.wmp', 'raster.wmp']) {
      final a = WmpArchive.open(p.join(fixtures, name));
      expect(a.ok, isTrue, reason: '$name: ${a.issues}');
      expect(a.manifest.projectName, expected[name]['project_name']);
      expect(a.manifest.layers.length, (expected[name]['layers'] as List).length);
      a.close();
    }
  });

  test('corrupt package is rejected with a message, no crash', () async {
    final r = await importWmp(p.join(fixtures, 'corrupt_truncated.wmp'), library.path);
    expect(r.success, isFalse);
    expect(r.items.first.status, ImportStatus.error);
    expect(() => WmpArchive.open(p.join(fixtures, 'missing.wmp')), throwsA(isA<WmpException>()));
  });

  test('a package whose uid is a path ("../userdata") is refused and deletes nothing', () async {
    final evil = rezipFixture(library.path, (m) => (m['project'] as Map)['uid'] = '../userdata');
    final projects = Directory(p.join(library.path, 'projects'))..createSync();
    final marker = File(p.join(library.path, 'userdata', 'annotations.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync('{"annotations": []}');

    final r = await importWmp(evil.path, projects.path);
    expect(r.success, isFalse);
    expect(r.items.any((i) => i.message.contains('uid')), isTrue);
    expect(marker.existsSync(), isTrue, reason: 'user data next to the library must survive');
    expect(projects.listSync(), isEmpty);
  });

  test('a package with errors is reported and not installed, and keeps the good copy', () async {
    final good = await importWmp(p.join(fixtures, 'vectors.wmp'), library.path);
    expect(good.success, isTrue);
    final bad = rezipFixture(p.dirname(library.path), (m) => ((m['assets'] as List).first as Map)['size'] = 1);
    final r = await importWmp(bad.path, library.path);
    bad.deleteSync();
    expect(r.success, isFalse);
    expect(r.projectDir, isNull);
    expect(r.items.any((i) => i.message.contains('size differs')), isTrue);
    // the earlier good import of the same project is still there, nothing half-written next to it
    expect(Directory(library.path).listSync().map((e) => p.basename(e.path)), [p.basename(good.projectDir!)]);
    expect(File(p.join(good.projectDir!, 'project.json')).existsSync(), isTrue);
  });

  test('vector fixture imports: layers, order, attributes, documents, styles', () async {
    final r = await importWmp(p.join(fixtures, 'vectors.wmp'), library.path);
    expect(r.success, isTrue, reason: r.items.map((i) => '${i.component}: ${i.message}').join('\n'));
    final m = loadManifest(r.projectDir!);
    final exp = expected['vectors.wmp'];
    expect([for (final l in m.layers) l.name], [for (final l in exp['layers']) l['name']]);
    expect(m.legendTitle, exp['legend_title']);
    // every component reported
    expect(r.items.where((i) => i.component.startsWith('Layer')).length, m.layers.length);
    expect(r.items.where((i) => i.status == ImportStatus.error), isEmpty);

    final gpkg = GpkgReader(p.join(r.projectDir!, 'data', 'vectors.gpkg'));
    for (final el in exp['layers'] as List) {
      final layer = m.layer(el['uid'] as String)!;
      expect(gpkg.count(layer.table!), el['feature_count']);
      final first = gpkg.all(layer, geometry: false).first;
      (el['first_row'] as Map).forEach((k, v) {
        if (k != 'fid' && k != 'wmp_fid') expect(first.attributes[k], v, reason: '${layer.name}.$k');
      });
    }
    // document links resolve to real features through the feature key
    final permits = m.layers.firstWhere((l) => l.name == 'Izin Tambang');
    expect(permits.featureKey, 'permit_no');
    final linked = m.documents.single.links.where((l) => l.target == 'feature').map((l) => l.key!).toList()..sort();
    expect(linked, ['IUP-0001', 'IUP-0003']);
    for (final key in linked) {
      expect(gpkg.byKey(permits, key), hasLength(1));
    }
    expect(m.documentsForFeature(permits.uid, 'IUP-0001'), hasLength(1));
    gpkg.close();

    // display copy: wells has 4 features, one without geometry → 3 drawn
    final wells = m.layers.firstWhere((l) => l.name == 'Wells');
    final geo = jsonDecode(File(p.join(r.projectDir!, 'display', '${wells.uid}.geojson')).readAsStringSync());
    expect((geo['features'] as List).length, 3);
    expect(geo['features'][0]['properties'].containsKey('status'), isTrue, reason: 'rule filter field kept');

    // styles translate for every layer kind present
    final styles = loadStyles(r.projectDir!);
    for (final layer in m.layers.where((l) => l.isVector)) {
      final t = translateLayerStyle(layer: layer, styles: styles, sourceId: 's');
      expect(t.layers, isNotEmpty, reason: layer.name);
      expect(t.notes.where((n) => n.contains('not supported')), isEmpty);
    }
  });

  test('raster fixture imports offline tiles', () async {
    final r = await importWmp(p.join(fixtures, 'raster.wmp'), library.path);
    expect(r.success, isTrue);
    final item = r.items.firstWhere((i) => i.component.contains('DEM tiles'));
    expect(item.status, ImportStatus.loaded);
    expect(item.message, contains('zoom 12–14'));
  });

  test('re-import replaces the project atomically', () async {
    final a = await importWmp(p.join(fixtures, 'vectors.wmp'), library.path);
    final b = await importWmp(p.join(fixtures, 'vectors.wmp'), library.path);
    expect(a.projectDir, b.projectDir);
    expect(Directory('${b.projectDir}.importing').existsSync(), isFalse);
  });

  final real = Platform.environment['WMP_REAL'];
  test('owner\'s real Builder package (local only, never committed)', () async {
    final r = await importWmp(real!, library.path, progress: (f, s) {});
    for (final i in r.items) {
      // ignore: avoid_print
      print('${i.status.name.padRight(7)} ${i.component}: ${i.message}');
    }
    expect(r.success, isTrue);
    expect(r.items.where((i) => i.status == ImportStatus.error), isEmpty);
  }, skip: real == null ? 'set WMP_REAL=<path to a real .wmp> to run' : false, timeout: const Timeout(Duration(minutes: 10)));
}
