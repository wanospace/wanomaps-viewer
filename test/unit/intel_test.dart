import 'dart:io';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/connectors/firms.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/intel/fire_style.dart';
import 'package:wanomaps_viewer/intel/http_cache.dart';

// Rows copied from the public FIRMS Southeast Asia files of 2026-12-02/03 (real detections).
const viirs = '''latitude,longitude,bright_ti4,scan,track,acq_date,acq_time,satellite,confidence,version,bright_ti5,frp,daynight
-2.5513,116.05457,331.29,0.43,0.38,2026-12-02,0559,N20,nominal,2.0NRT,292.91,3.06,D
-2.28279,116.06244,336.82,0.44,0.38,2026-12-02,0559,N20,high,2.0NRT,299.44,7.09,D
14.1,100.5,330.0,0.4,0.4,2026-12-02,0612,N20,low,2.0NRT,290.0,2.0,D
''';
const modis = '''latitude,longitude,brightness,scan,track,acq_date,acq_time,satellite,confidence,version,bright_t31,frp,daynight
-9.22886,152.88977,314.68,1.01,1.01,2026-12-02,0548,A,6,6.1NRT,296.96,6.42,D
1.2,116.3,320.1,1.1,1.0,2026-12-02,0548,A,85,6.1NRT,296.1,12.5,D
''';

/// Cache that answers from memory: a body per URL, or the failure of that URL.
class _FakeCache extends HttpCache {
  _FakeCache(this.bodies) : super(Directory.systemTemp.path);
  final Map<String, String?> bodies; // null body = the download failed
  @override
  Future<CachedBody> get(String url, {required Duration maxAge, bool force = false, bool Function(String body)? accept}) async {
    final b = bodies[url];
    if (b == null) throw ConnectorException('The provider has a temporary problem. Try again later.', offline: true);
    return CachedBody(b, DateTime.now(), fromCache: false);
  }
}

void main() {
  final j1 = FirmsSource.all.first, mod = FirmsSource.all.last;

  group('FIRMS: a satellite file that did not arrive is missing data, never "no fire"', () {
    final header = viirs.split('\n').first;
    Future<LayerResult> run(Map<FirmsSource, String?> files) => FirmsConnector(_FakeCache({
          for (final e in files.entries) e.key.url(TimeWindow.h24): e.value,
        })).fetch(area: AreaOfInterest.kalimantan, window: TimeWindow.h24, isCancelled: () => false);

    test('three VIIRS files fail, MODIS has none in the area → error, not "no detections"', () async {
      final files = {for (final s in FirmsSource.all) s: s == mod ? header : null};
      await expectLater(run(files), throwsA(isA<ConnectorException>().having((e) => e.message, 'message', kFirmsSomeMissing)));
    });

    test('some fail, others have detections → shown, with a warning', () async {
      final files = {for (final s in FirmsSource.all) s: s == j1 ? viirs : null};
      final r = await run(files);
      expect(r.status, FetchStatus.ok);
      expect(r.count, 2);
      expect(r.message, kFirmsSomeMissing);
    });

    test('every file arrived and holds nothing in the area → empty (a real zero)', () async {
      final r = await run({for (final s in FirmsSource.all) s: header});
      expect(r.status, FetchStatus.empty);
      expect(r.message, isEmpty);
    });
  });

  test('FIRMS VIIRS CSV → points inside Kalimantan only, UTC time, normalised confidence', () {
    final f = parseFirmsCsv(viirs, j1, AreaOfInterest.kalimantan);
    expect(f.length, 2, reason: 'the Thailand row is outside Kalimantan');
    final p = f.first['properties'] as Map;
    expect((f.first['geometry'] as Map)['coordinates'], [116.05457, -2.5513]);
    expect(DateTime.fromMillisecondsSinceEpoch(p['ms'] as int, isUtc: true), DateTime.utc(2026, 12, 2, 5, 59));
    expect(p['conf'], 'nominal');
    expect(p['frp'], 3.06);
    expect(p['bt'], 331.29, reason: 'VIIRS I4 brightness');
    expect(p['src'], 'VIIRS NOAA-20');
    expect([p['lon'], p['lat']], [116.05457, -2.5513], reason: 'exact coordinates kept for inspection');
    expect(parseFirmsCsv(viirs, j1, AreaOfInterest.seAsia).length, 3);
  });

  test('FIRMS MODIS CSV: numeric confidence, brightness column, area filter', () {
    final f = parseFirmsCsv(modis, mod, AreaOfInterest.kalimantan);
    expect(f.length, 1);
    final p = f.single['properties'] as Map;
    expect(p['conf'], 'high');
    expect(p['conf_raw'], '85');
    expect(p['bt'], 320.1);
    expect(firmsConfidence('6'), 'low');
    expect(firmsConfidence('30'), 'nominal');
    expect(firmsConfidence('l'), 'low');
    expect(firmsConfidence(''), 'unknown');
  });

  test('header-only file = no detections (not an error); wrong format = error', () {
    expect(parseFirmsCsv(viirs.split('\n').first, j1, AreaOfInterest.kalimantan), isEmpty);
    expect(() => parseFirmsCsv('a,b,c\n1,2,3', j1, AreaOfInterest.kalimantan), throwsA(isA<ConnectorException>()));
  });

  test('URLs follow the FIRMS file naming', () {
    expect(j1.url(TimeWindow.h48), '$kFirmsBase/noaa-20-viirs-c2/csv/J1_VIIRS_C2_SouthEast_Asia_48h.csv');
    expect(mod.url(TimeWindow.d7), '$kFirmsBase/modis-c6.1/csv/MODIS_C6_1_SouthEast_Asia_7d.csv');
  });

  test('age classes and low-confidence opacity', () {
    final now = DateTime.utc(2026, 12, 3, 6);
    int ms(int hAgo) => now.subtract(Duration(hours: hAgo)).millisecondsSinceEpoch;
    expect([fireAgeClass(ms(1), now), fireAgeClass(ms(10), now), fireAgeClass(ms(30), now), fireAgeClass(ms(60), now)], [0, 1, 2, 3]);
    final r = LayerResult(status: FetchStatus.ok, features: parseFirmsCsv(viirs, j1, AreaOfInterest.seAsia));
    final m = fireMapFeatures(r, now, 0.8);
    final ops = {for (final f in m) (f['properties'] as Map)['conf']: (f['properties'] as Map)['op']};
    expect(ops['nominal'], 0.8);
    expect(ops['low'], closeTo(0.36, 1e-9));
  });

  test('cache: fresh copy reused without a request; offline → last copy marked stale; no copy → error', () async {
    var requests = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      requests++;
      r.response.write(viirs);
      r.response.close();
    });
    final port = server.port;
    final url = 'http://127.0.0.1:$port/x.csv';
    final dir = Directory.systemTemp.createTempSync('intelcache');
    final cache = HttpCache(dir.path);
    final a = await cache.get(url, maxAge: const Duration(minutes: 20));
    expect(a.fromCache, isFalse);
    final b = await cache.get(url, maxAge: const Duration(minutes: 20));
    expect(b.fromCache, isTrue);
    expect(requests, 1);
    await server.close(force: true);
    final c = await cache.get(url, maxAge: Duration.zero);
    expect(c.stale, isTrue);
    expect(c.text, viirs);
    await expectLater(cache.get('http://127.0.0.1:$port/other.csv', maxAge: Duration.zero),
        throwsA(isA<ConnectorException>().having((e) => e.offline, 'offline', isTrue)));
    dir.deleteSync(recursive: true);
  });
}
