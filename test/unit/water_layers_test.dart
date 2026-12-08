import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/catalog.dart';
import 'package:wanomaps_viewer/intel/connectors/water.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/intel/point_reading.dart';

void main() {
  test('flood & water layers are listed, drawn and honest about their kind', () {
    for (final w in waterLayers) {
      expect(overlayDatasets.map((d) => d.id), contains(w.id));
      expect(rasterOverlays.map((o) => o.$1), contains(w.id));
      expect(w.legend.every((l) => w.meaning.containsKey(l.$1)), isTrue, reason: w.id);
      expect(w.empty, contains('not mean safe'), reason: w.id); // no colour is never "safe"
      expect(w.tiles, anyOf(contains('{z}/{x}/{y}'), contains('{bbox-epsg-3857}')));
    }
    final hazard = waterLayer('flood-hazard-100y')!;
    expect(hazard.def.kind, DataKind.model);
    expect(hazard.def.name, contains('model'));
    expect(hazard.theme, contains('Model'));
    expect(waterLayer('gsw-occurrence')!.def.kind, DataKind.historical);
  });

  test('surface water occurrence: the red→blue ramp gives the percentage; transparent is not zero', () {
    final always = occurrenceFromPixel(0, 0, 255, 255);
    expect((always.label, always.value), ('Always water (100%)', 100));
    final rare = occurrenceFromPixel(252, 0, 2, 3);
    expect((rare.label, rare.value), ('Water rarely (under 25% of views)', 1));
    expect(occurrenceFromPixel(0x91, 0, 0x6D, 110).label, 'Water sometimes (25–50%)'); // 43%
    final none = occurrenceFromPixel(0, 0, 0, 0);
    expect(none.noData, isTrue);
    expect(none.value, isNull);
    expect(occurrenceFromPixel(10, 200, 30, 255).label, 'Unknown class colour');
  });

  test('seasonality: 12 exact colours are 1–12 months', () {
    expect(kSeasonalityColors.length, 12);
    expect(seasonalityFromPixel(0x8C, 0xC6, 0xE4, 255).value, 1);
    expect(seasonalityFromPixel(0x59, 0x7E, 0xCF, 255).label, 'Water 4–6 months');
    final p = seasonalityFromPixel(0, 0, 0xAA, 255);
    expect((p.label, p.value), ('Water all 12 months', 12));
    expect(seasonalityFromPixel(0, 0, 0, 0).noData, isTrue);
    expect(seasonalityFromPixel(0x8C, 0xC6, 0xE5, 255).noData, isTrue); // near miss is not guessed
  });

  test('flood hazard: the service legend colours are the depth classes', () {
    expect(floodHazardFromPixel(0xB8, 0xDB, 0xFF, 255).label, 'Shallow (0.1–1 m)');
    expect(floodHazardFromPixel(0x33, 0x38, 0xFF, 255).label, 'Permanent water body');
    final out = floodHazardFromPixel(0, 0, 0, 0);
    expect(out.noData, isTrue);
    expect(out.label, contains('not mean safe'));
    expect(floodHazardFromPixel(0x33, 0x66, 0xFE, 255).noData, isTrue);
  });
}
