// Live check against the CHIRPS servers. Skipped unless WANOMAPS_LIVE=1 (network, ~3 MB).
import 'dart:io';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/connectors/chirps.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/intel/http_cache.dart';

void main() {
  final live = Platform.environment['WANOMAPS_LIVE'] == '1';
  test('Kalimantan, October 2026, compared with normal', () async {
    final dir = Directory.systemTemp.createTempSync('chirps');
    final c = ChirpsConnector(HttpCache(dir.path));
    final r = await c.fetch(
      area: AreaOfInterest.kalimantan,
      window: TimeWindow.h24,
      isCancelled: () => false,
      options: const {'chirps.month': '2026-10', 'chirps.mode': 'percent'},
    );
    expect(r.status, FetchStatus.ok);
    final g = r.grid!;
    // public city points; values printed for the record
    for (final (name, lon, lat) in [('Samarinda', 117.15, -0.5), ('Pontianak', 109.33, -0.03), ('Palangkaraya', 113.92, -2.21)]) {
      // ignore: avoid_print
      print('$name: ${g.valueAt(lon, lat)?.toStringAsFixed(1)} mm, normal ${g.normalAt(lon, lat)?.toStringAsFixed(1)} mm');
    }
    // Pontianak: same value as the independent Python read of the same file (points on a pixel edge can
    // pick the neighbour, so a point inside a pixel is used)
    expect(g.valueAt(109.33, -0.03), closeTo(250.7, 0.5));
    expect(g.normalAt(109.33, -0.03), inInclusiveRange(150, 500));
    expect(g.valueAt(112, -5), isNull); // Java Sea: no data
    expect(r.image!.length, greaterThan(1000));
    // ignore: avoid_print
    print('grid ${g.width}x${g.height}, ${r.bytes} bytes read, png ${r.image!.length} bytes');
    dir.deleteSync(recursive: true);
  }, skip: live ? false : 'set WANOMAPS_LIVE=1', timeout: const Timeout(Duration(minutes: 3)));
}
