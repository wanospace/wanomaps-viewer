import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/app/i18n_id.dart';
import 'package:wanomaps_viewer/app/whats_new.dart';
import 'package:wanomaps_viewer/intel/catalog.dart';
import 'package:wanomaps_viewer/intel/connectors/gov_maps.dart';
import 'package:wanomaps_viewer/intel/connectors/landcover.dart';
import 'package:wanomaps_viewer/intel/connectors/water.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';

/// Every text the catalogue shows about a dataset has an Indonesian entry.
void main() {
  test('dataset texts are translated', () {
    final texts = <String>{
      for (final c in DataCategory.values) c.label,
      for (final k in DataKind.values) ...[k.label, k.meaning],
      for (final d in allDatasets) ...[
        d.name, d.description, d.provider, d.license, d.coverage, d.resolution, d.period, d.updateFrequency,
        ...d.limitations,
      ],
      for (final g in allGovLayers) ...[g.attribution, g.theme, for (final (l, _) in g.legend) l, ...g.fields.values],
      for (final (n, _) in kLandCoverLegend) n,
      ...kLandCoverMeaning.values,
      for (final w in waterLayers) ...[w.attribution, w.theme, w.empty, for (final (l, _) in w.legend) l, ...w.meaning.values],
      'Water in {p}% of clear satellite views, 1984–2021.', 'Water {n} of 12 months in 2021.',
      kTagline, kAppSummary, ...kFeatures,
      for (final k in NoteKind.values) k.label,
      for (final r in kReleases) ...[r.title, for (final (_, n) in r.notes) n],
    }..removeWhere((t) => t.trim().isEmpty);
    final missing = [for (final t in texts) if (!kIndonesian.containsKey(t)) t];
    final out = Platform.environment['WANOMAPS_I18N_OUT'];
    if (out != null) File(out).writeAsStringSync(missing.join('\n=====\n'));
    expect(missing, isEmpty, reason: '${missing.length} untranslated');
  });
}
