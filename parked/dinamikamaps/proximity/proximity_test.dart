import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:wanomaps_viewer/geo/geodesy.dart';
import 'package:wanomaps_viewer/intel/proximity.dart';
import 'package:wanomaps_viewer/projects/import_service.dart';
import 'package:wanomaps_viewer/wmp/gpkg_reader.dart';
import 'package:wanomaps_viewer/wmp/wmp_archive.dart';

/// A ~1.1 km square block with a 220 m square hole, near the equator.
AreaFeature square(String name, double lon0, double lat0, {double size = 0.01}) => AreaFeature.nested(
      layerUid: 'l',
      layerName: 'Blocks',
      fid: name.hashCode,
      name: name,
      group: 'Afd I',
      polygons: [
        [
          [[lon0, lat0], [lon0 + size, lat0], [lon0 + size, lat0 + size], [lon0, lat0 + size], [lon0, lat0]],
          [
            [lon0 + 0.004, lat0 + 0.004],
            [lon0 + 0.006, lat0 + 0.004],
            [lon0 + 0.006, lat0 + 0.006],
            [lon0 + 0.004, lat0 + 0.006],
            [lon0 + 0.004, lat0 + 0.004]
          ],
        ]
      ],
    );

Map<String, Object?> fire(double lon, double lat, {int ms = 1000}) => {
      'type': 'Feature',
      'properties': {'lon': lon, 'lat': lat, 'ms': ms},
      'geometry': {'type': 'Point', 'coordinates': [lon, lat]},
    };

void main() {
  final a12 = square('A12', 117.0, 0.5);
  final b07 = square('B07', 117.03, 0.5);

  test('inside, hole and outside distances', () {
    expect(distanceToArea(117.002, 0.502, a12), 0);
    // centre of the hole: not inside the block, ~111 m from the hole edge
    expect(distanceToArea(117.005, 0.005 + 0.5, a12), closeTo(111, 2));
    // 0.001° east of the block edge ≈ 111 m
    final d = distanceToArea(117.011, 0.505, a12);
    expect(d, closeTo(distance([117.011, 0.505], [117.01, 0.505]), 1));
  });

  test('report assigns each detection to its nearest block within the zone', () {
    final r = computeProximity([
      fire(117.002, 0.502, ms: 5), // inside A12
      fire(117.003, 0.503, ms: 9), // inside A12
      fire(117.0115, 0.505), // ~170 m from A12
      fire(117.0285, 0.505), // ~170 m from B07
      fire(117.2, 0.5), // far away
    ], [a12, b07], 1000);
    expect(r.inside, 2);
    expect(r.near, 2);
    expect(r.hits.first.area.name, 'A12');
    expect(r.hits.first.inside, 2);
    expect(r.hits.first.near, 1);
    expect(r.hits.first.newestMs, 1000);
    expect(r.hits[1].area.name, 'B07');
    expect(r.hits[1].nearest, closeTo(167, 3));
    // smaller zone: the nearby ones drop out
    expect(computeProximity([fire(117.0115, 0.505)], [a12, b07], 100).total, 0);
  });

  test('no blocks or no detections give an empty report, never a fake zero area', () {
    expect(computeProximity([fire(117.002, 0.502)], const [], 1000).hits, isEmpty);
    expect(computeProximity(const [], [a12], 1000).total, 0);
  });

  test('field guesses', () {
    expect(guessField(['OBJECTID', 'Blok', 'AFDELING'], kBlockNameFields), 'Blok');
    expect(guessField(['OBJECTID', 'BLOK', 'AFD'], kBlockGroupFields), 'AFD');
    expect(guessField(['ID'], kBlockNameFields), isNull);
    expect(formatNearDistance(0), 'inside');
    expect(formatNearDistance(167), '170 m');
    expect(formatNearDistance(1530), '1.5 km');
  });

  // Local check against a real plantation project (not in the repository).
  final local = p.join('local_test_data', 'Builder_v070.wmp');
  test('real block layers load and label points fall inside their blocks', () async {
    final lib = Directory.systemTemp.createTempSync('prox_');
    try {
      final res = await importWmp(local, lib.path);
      final m = loadManifest(res.projectDir!);
      final gpkg = GpkgReader(p.join(res.projectDir!, 'data', 'vectors.gpkg'));
      final blocks = m.layers.firstWhere((l) => l.name == 'Aresta_Inti');
      final labels = m.layers.firstWhere((l) => l.name == 'Anotasi_Label_Blok_Inti');
      final areas = loadBlockAreas(gpkg, blocks, p.join(res.projectDir!, 'display', '${blocks.uid}.geojson'),
          nameField: 'BLOK', groupField: 'AFDELING');
      final full = areasFromRecords(gpkg.all(blocks), layerUid: blocks.uid, layerName: blocks.name, nameField: 'BLOK', groupField: 'AFDELING');
      expect(areas.length, full.length);
      // same names as the full-resolution load (names come from the GeoPackage attributes)
      final names = {for (final a in full) a.fid: a.label};
      expect(areas.every((a) => names[a.fid] == a.label), isTrue);
      expect(areas.length, greaterThan(1000));
      var inside = 0, total = 0;
      for (final r in gpkg.all(labels)) {
        final c = r.geometry.coordinates as List;
        final n = nearestArea((c[0] as num).toDouble(), (c[1] as num).toDouble(), areas, 50);
        total++;
        if (n != null && n.metres == 0) inside++;
      }
      gpkg.close();
      // annotation points are placed inside their blocks
      expect(inside / total, greaterThan(0.8));
      WmpArchive.open(local).close();
    } finally {
      try {
        lib.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows may hold the SQLite file a moment longer; the OS temp folder is cleaned anyway
      }
    }
  }, skip: File(local).existsSync() ? false : 'local test project not present');
}
