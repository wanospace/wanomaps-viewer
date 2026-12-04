import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/connectors/gov_maps.dart';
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

  test('paused layers are not offered', () {
    expect(govLayer('plantation-permits'), isNull);
    expect(govLayer('hgu-palm'), isNull);
    expect(govLayer('pippib'), isNotNull);
  });
}
