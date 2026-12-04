// Live status of every Map Intelligence connector, paused government layers included.
// Skipped unless WANOMAPS_LIVE=1 (network). Prints one line per connector for map_intelligence_status.md.
import 'dart:io';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/connectors/chirps.dart';
import 'package:wanomaps_viewer/intel/connectors/firms.dart';
import 'package:wanomaps_viewer/intel/connectors/gov_maps.dart';
import 'package:wanomaps_viewer/intel/connectors/landcover.dart';
import 'package:wanomaps_viewer/intel/connectors/rain.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/intel/http_cache.dart';

void main() {
  final live = Platform.environment['WANOMAPS_LIVE'] == '1';
  test('every connector answers with real data or an honest error', () async {
    final dir = Directory.systemTemp.createTempSync('live');
    final cache = HttpCache(dir.path);
    final get = govProbeGet;
    govProbeGet = (u) async {
      try {
        return await get(u);
      } catch (e) {
        // ignore: avoid_print
        print('  probe ${u.host}: ${e.runtimeType}: $e');
        rethrow;
      }
    };
    final connectors = <String, Connector>{
      'firms': FirmsConnector(cache),
      'rain': RainConnector(cache),
      'landcover': LandCoverConnector(),
      'chirps': ChirpsConnector(cache),
      for (final g in allGovLayers) g.id: GovConnector(g),
    };
    for (final MapEntry(key: id, value: c) in connectors.entries) {
      final sw = Stopwatch()..start();
      String line;
      try {
        final r = await c.fetch(area: AreaOfInterest.kalimantan, window: TimeWindow.h24, isCancelled: () => false);
        line = '${r.status.name} count=${r.count} tiles=${r.tiles != null} image=${r.image != null} '
            'valid=${r.validTime?.toIso8601String() ?? '-'} msg="${r.message}"';
        // An error must say why; "ok" must have something to draw.
        if (r.status == FetchStatus.error) expect(r.message, isNotEmpty, reason: id);
        if (r.status == FetchStatus.ok) expect(r.drawn, isTrue, reason: id);
      } on ConnectorException catch (e) {
        line = 'error (exception) msg="${e.message}"';
      }
      final paused = kPausedGovLayers.contains(id) ? ' [paused in app]' : '';
      // ignore: avoid_print
      print('$id$paused: $line ${sw.elapsedMilliseconds} ms');
    }
    dir.deleteSync(recursive: true);
  }, skip: live ? false : 'set WANOMAPS_LIVE=1', timeout: const Timeout(Duration(minutes: 5)));
}
