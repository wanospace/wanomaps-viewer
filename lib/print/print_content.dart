/// What the printed sheet says: subtitle, legend of what is on the map, map information and
/// credits, in the user's language. Generic content only; every date shown is the data's own date.
library;

import 'dart:typed_data';

import '../app/i18n.dart';
import '../app/app_info.dart' show kAppVersion;
import '../intel/connectors/chirps.dart';
import '../intel/connectors/gov_maps.dart';
import '../intel/connectors/landcover.dart';
import '../intel/connectors/water.dart';
import '../intel/connectors/rain.dart';
import '../intel/connectors/weather.dart' show zoneName;
import '../intel/fire_style.dart';
import '../intel/intel_controller.dart';
import '../intel/intel_sheets.dart' show classRange, hhmm, monthLabel, rainTimeLabel;
import '../userdata/annotation.dart';
import '../wmp/wmp_color.dart';
import 'print_geometry.dart';
import 'print_pdf.dart';

String _deg(double v, {required bool lat}) =>
    '${v.abs().toStringAsFixed(4)}° ${lat ? (v < 0 ? 'S' : 'N') : (v < 0 ? 'W' : 'E')}';

/// "4 December 2026, 14:05 WITA" in the phone's time zone.
String issuedText(DateTime local) =>
    '${local.day} ${monthLabel(local.year, local.month)}, ${hhmm(local)} ${zoneName(local.timeZoneOffset, local.timeZoneName)}';

String paperText(PrintLayout l) => tr(l.paperName);

int _argb(String? wmp, int orElse) => parseWmpColor(wmp) ?? orElse;

/// The themes on the map, most specific first (data layers, then the user's own data).
List<String> mapThemes({required IntelState intel, bool project = false, bool imported = false, bool marks = false}) {
  final on = intel.active;
  return [
    if (on.contains('firms') && intel.resultOf('firms').features.isNotEmpty) tr('Firespot'),
    if (on.contains('chirps') && intel.resultOf('chirps').image != null) tr('Monthly Rainfall'),
    if (on.contains('rain') && intel.resultOf('rain').tiles != null) tr('Rain Now'),
    if (on.contains('landcover') && intel.resultOf('landcover').tiles != null) tr('Land Cover'),
    for (final w in waterLayers)
      if (on.contains(w.id) && intel.resultOf(w.id).tiles != null) tr(w.theme),
    for (final g in govLayers)
      if (on.contains(g.def.id) && intel.resultOf(g.def.id).tiles != null) tr(g.theme),
    if (project) tr('Project Data'),
    if (imported) tr('Imported Data'),
    if (marks) tr('Field Marks'),
  ];
}

/// "Firespot Map", "Peta Firespot dan Tutupan Lahan": at most two themes in the title.
String mapTitle(List<String> themes) {
  if (themes.isEmpty) return tr('Location Map');
  final t = themes.length == 1 ? themes.first : trf('{a} and {b}', {'a': themes[0], 'b': themes[1]});
  return trf('{theme} Map', {'theme': t});
}

/// File name for the PDF: "WanoMaps - Peta Firespot 2026-12-04.pdf".
String printFileName(String title, DateTime now) {
  final safe = title.replaceAll(RegExp(r'[^\w\- ]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  String two(int v) => v.toString().padLeft(2, '0');
  return 'WanoMaps - ${safe.isEmpty ? tr('Map') : safe} ${now.year}-${two(now.month)}-${two(now.day)}.pdf';
}

String _rainRange(int i) {
  final v = kRainLegend[i].$1;
  if (i == kRainLegend.length - 1) return '> ${v.replaceAll('+', '')} mm/h';
  return '$v–${kRainLegend[i + 1].$1.replaceAll('+', '')} mm/h';
}

PrintSheet composeSheet({
  required PrintLayout layout,
  required PrintExtent extent,
  required Uint8List mapImage,
  required String title,
  required String? basemapName,
  required String? projectName,
  required List<Annotation> annotations, // the ones shown on the map
  required int tracks,
  List<(String, String)> imported = const [], // name, colour ('' for map images) of imported data on the map
  required IntelState intel,
  required String attribution,
  required DateTime now,
  Uint8List? logo,
  bool utmGrid = false,
}) {
  final scale = scaleText(scaleDenominator(extent, layout.map.w));
  final paper = paperText(layout);

  final legend = <LegendEntry>[
    if (basemapName != null) LegendEntry('${tr('Basemap')}: $basemapName'),
    if (projectName != null) LegendEntry('${tr('Project data')}: $projectName'),
  ];
  final points = annotations.where((a) => a.geometryType == 'Point').toList();
  final lines = annotations.where((a) => a.geometryType == 'LineString').toList();
  final areas = annotations.where((a) => a.geometryType == 'Polygon').toList();
  if (points.isNotEmpty) {
    legend.add(LegendEntry(trf('Markers ({n})', {'n': points.length}), symbol: LegendSymbol.point, color: _argb(points.first.color, 0xFFE53935)));
  }
  if (lines.isNotEmpty) {
    legend.add(LegendEntry(trf('Lines ({n})', {'n': lines.length}), symbol: LegendSymbol.line, color: _argb(lines.first.color, 0xFF1E88E5)));
  }
  if (areas.isNotEmpty) {
    legend.add(LegendEntry(trf('Areas ({n})', {'n': areas.length}), symbol: LegendSymbol.fill, color: _argb(areas.first.color, 0xFF43A047)));
  }
  if (tracks > 0) {
    legend.add(LegendEntry(trf('GPS tracks ({n})', {'n': tracks}), symbol: LegendSymbol.line, color: 0xFFD81B60));
  }

  // Map images (PDF maps, pictures) carry their own legend and are named after the file, which is
  // often an internal register number: one plain line for all of them, without file names.
  final vectors = [for (final i in imported) if (i.$2.isNotEmpty) i];
  final images = imported.length - vectors.length;
  for (final (name, color) in vectors.take(6)) {
    legend.add(LegendEntry(name, symbol: LegendSymbol.line, color: _argb(color, 0xFF7B1FA2)));
  }
  if (vectors.length > 6) legend.add(LegendEntry(trf('+{n} more imported layers', {'n': vectors.length - 6})));
  if (images > 0) legend.add(LegendEntry(images == 1 ? tr('Map image (see its own legend)') : trf('Map images ({n}, see their own legends)', {'n': images})));

  final on = intel.active;
  if (on.contains('firms')) {
    final r = intel.resultOf('firms');
    if (r.features.isNotEmpty) {
      legend.add(LegendEntry(
        tr('Fire hotspots (NASA FIRMS), age of detection'),
        symbol: LegendSymbol.classes,
        classes: [for (final c in kFireAgeClasses) (c.label, 0xFF000000 | int.parse(c.color.substring(1), radix: 16))],
        note: [
          tr('Satellite heat detections, not confirmed fires.'),
          if (r.fetchedAt != null) trf('Downloaded {date}', {'date': issuedText(r.fetchedAt!.toLocal())}),
        ].join(' '),
      ));
    }
  }
  if (on.contains('rain')) {
    final r = intel.resultOf('rain');
    if (r.tiles != null) {
      legend.add(LegendEntry(
        tr('Rain rate (mm/h)'),
        symbol: LegendSymbol.classes,
        classes: [for (var i = 0; i < kRainLegend.length; i++) (_rainRange(i), kRainLegend[i].$2)],
        note: [
          if (r.validTime != null) rainTimeLabel(r.validTime!),
          tr('NASA IMERG satellite estimate'),
        ].join(' · '),
      ));
    }
  }
  if (on.contains('chirps')) {
    final r = intel.resultOf('chirps');
    if (r.image != null) {
      final percent = chirpsPercent(intel.options);
      final vt = r.validTime;
      legend.add(LegendEntry(
        percent ? tr('Monthly rainfall compared with normal (%)') : tr('Monthly rainfall (mm)'),
        symbol: LegendSymbol.classes,
        classes: [
          for (var i = 0; i < (percent ? kChirpsPercentLegend : kChirpsTotalLegend).length; i++)
            (classRange(percent ? kChirpsPercentLegend : kChirpsTotalLegend, i), (percent ? kChirpsPercentLegend : kChirpsTotalLegend)[i].$3),
        ],
        note: [
          if (vt != null) monthLabel(vt.year, vt.month),
          tr('CHIRPS v3 estimate'),
        ].join(' · '),
      ));
    }
  }
  if (on.contains('landcover')) {
    final r = intel.resultOf('landcover');
    if (r.drawn) {
      legend.add(LegendEntry(
        trf('Land cover {year}', {'year': landCoverYear(intel.options)}),
        symbol: LegendSymbol.classes,
        classes: [for (final (name, color) in kLandCoverLegend) (tr(name), color)],
        note: tr('Sentinel-2 10 m (Esri, Impact Observatory). Plantations show as trees.'),
      ));
    }
  }

  for (final w in waterLayers) {
    if (!on.contains(w.id) || !intel.resultOf(w.id).drawn) continue;
    legend.add(LegendEntry(
      tr(w.def.name),
      symbol: LegendSymbol.classes,
      classes: [for (final (label, color) in w.legend) (tr(label), color)],
      note: '${tr(w.attribution)}. ${tr(w.empty)}',
    ));
  }

  for (final g in govLayers) {
    if (!on.contains(g.def.id) || !intel.resultOf(g.def.id).drawn) continue;
    legend.add(LegendEntry(
      tr(g.def.name),
      symbol: LegendSymbol.classes,
      classes: [for (final (label, color) in g.legend) (tr(label), color)],
      note: tr(g.attribution),
    ));
  }

  final info = <(String, String)>[
    (tr('Coordinate system'), 'WGS 84 / Pseudo-Mercator (EPSG:3857)'),
    (
      tr('Grid'),
      switch (utmGrid ? utmGridLines(extent) : null) {
        final g? => trf('UTM zone {zone} (WGS 84), every {step}', {'zone': '${g.zone}${g.north ? 'N' : 'S'}', 'step': distanceLabel(g.step, km: g.step >= 1000)}),
        null => tr('geographic degrees (WGS 84)'),
      },
    ),
    (tr('Map centre'), '${_deg(extent.centreLat, lat: true)}, ${_deg(extent.centreLon, lat: false)}'),
    (tr('Extent'), '${_deg(extent.west, lat: false)} – ${_deg(extent.east, lat: false)}\n'
        '${_deg(extent.south, lat: true)} – ${_deg(extent.north, lat: true)}'),
    (tr('Scale'), '$scale ${trf('on {paper}', {'paper': paper})}'),
    (tr('Issued'), issuedText(now)),
    (tr('Made with'), 'WanoMaps $kAppVersion'),
  ];

  return PrintSheet(
    layout: layout,
    extent: extent,
    mapImage: mapImage,
    title: title,
    subtitle: trf('Issued {date}', {'date': issuedText(now)}),
    legendTitle: tr('LEGEND'),
    legend: legend,
    infoTitle: tr('MAP INFORMATION'),
    info: info,
    disclaimer: tr('For general information. Satellite and model layers are estimates; check important details in the field.'),
    northLabel: tr('NORTH'),
    scaleLabel: tr('Scale'),
    note: trf('Print at 100% on {paper}; the scale is true along the centre line of the map. Coordinates embedded (GeoPDF).', {'paper': paper}),
    credits: '$attribution · ${tr('Map engine')}: MapLibre Native',
    logo: logo,
    utmGrid: utmGrid,
  );
}
