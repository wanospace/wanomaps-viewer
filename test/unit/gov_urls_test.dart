import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/connectors/gov_maps.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/print/print_style.dart';

void main() {
  test('every government tile request stays under the server URL limit (~8,000 characters)', () {
    final out = StringBuffer();
    for (final l in allGovLayers) {
      for (final labels in [false, true]) {
        for (final t in splitTileTemplates(l.tilesFor(labels: labels))) {
          expect(t.length, lessThan(7800), reason: '${l.id} labels=$labels');
          out.writeln('${l.id}\t$labels\t$t');
        }
      }
    }
    final dump = Platform.environment['WANOMAPS_GOV_URLS'];
    if (dump != null) File(dump).writeAsStringSync(out.toString());
  });

  test('oil palm permits come in parts that together hold all 29 regency layers', () {
    final l = allGovLayers.firstWhere((g) => g.id == 'plantation-permits');
    final parts = splitTileTemplates(l.tilesFor(labels: true));
    expect(parts.length, 6);
    final ids = <int>{};
    for (final p in parts) {
      ids.addAll(RegExp(r'mapLayerId%22%3A(\d+)').allMatches(p).map((m) => int.parse(m.group(1)!)));
    }
    expect(ids, {for (var i = 28; i <= 49; i++) i, for (var i = 51; i <= 57; i++) i});
  });

  group('server probe: a failed government server reads "no data", never an empty map', () {
    final pippib = govLayer('pippib')!;
    final mining = govLayer('iup-mining')!;
    late List<Uri> asked;
    void answer((int, String?) Function(Uri) f) {
      resetGovProbes();
      asked = [];
      govProbeGet = (u) async {
        asked.add(u);
        return f(u);
      };
    }

    Future<LayerResult> fetch(GovLayer l, {bool force = false}) => GovConnector(l).fetch(
        area: AreaOfInterest.kalimantan, window: TimeWindow.h24, isCancelled: () => false, force: force);

    test('image answer → shown, with a filled-in box', () async {
      answer((_) => (200, 'image/png'));
      final r = await fetch(pippib);
      expect(r.status, FetchStatus.ok);
      expect(r.tiles, isNotNull);
      expect(asked.single.toString(), isNot(contains('{bbox')));
      expect(asked.single.queryParameters['bbox']!.split(',').length, 4);
    });

    test('JSON error with HTTP 200 (ArcGIS style) → refused, tiles kept', () async {
      answer((_) => (200, 'application/json'));
      final r = await fetch(mining);
      expect(r.status, FetchStatus.error);
      expect(r.message, kGovRefused);
      expect(r.tiles, isNotNull);
    });

    test('HTTP 400 → refused', () async {
      answer((_) => (400, 'text/html'));
      expect((await fetch(pippib)).message, kGovRefused);
    });

    test('no network → offline; timeout → no answer', () async {
      answer((_) => throw const SocketException('no route'));
      expect((await fetch(pippib)).message, kGovOffline);
      answer((_) => throw TimeoutException('slow'));
      expect((await fetch(pippib)).message, kGovNoAnswer);
    });

    test('a server that answered is not asked again within 10 minutes unless forced', () async {
      answer((_) => (200, 'image/png'));
      await fetch(pippib);
      await fetch(pippib);
      expect(asked.length, 1);
      await fetch(pippib, force: true);
      expect(asked.length, 2);
    });
  });

  test('paused layers are not offered', () {
    expect(govLayer('plantation-permits'), isNull);
    expect(govLayer('hgu-palm'), isNull);
    expect(govLayer('pippib'), isNotNull);
  });
}
