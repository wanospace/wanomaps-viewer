/// What the printed sheet says: subtitle, legend of what is on the map, map information and
/// credits, in the user's language. Generic content only; every date shown is the data's own date.
library;

import 'dart:typed_data';

import '../app/i18n.dart';
import '../app/settings_screen.dart' show kAppVersion;
import '../intel/connectors/chirps.dart';
import '../intel/connectors/landcover.dart';
import '../intel/connectors/rain.dart';
import '../intel/connectors/weather.dart' show zoneName;
import '../intel/fire_style.dart';
import '../intel/intel_controller.dart';
import '../intel/intel_sheets.dart' show hhmm, monthLabel, rainTimeLabel;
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

  for (final (name, color) in imported.take(6)) {
    legend.add(color.isEmpty ? LegendEntry(name) : LegendEntry(name, symbol: LegendSymbol.line, color: _argb(color, 0xFF7B1FA2)));
  }
  if (imported.length > 6) legend.add(LegendEntry(trf('+{n} more imported layers', {'n': imported.length - 6})));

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
        classes: kRainLegend,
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
        classes: [for (final (_, label, color) in percent ? kChirpsPercentLegend : kChirpsTotalLegend) (label, color)],
        note: [
          if (vt != null) monthLabel(vt.year, vt.month),
          tr('CHIRPS v3 estimate'),
        ].join(' · '),
      ));
    }
  }
  if (on.contains('landcover')) {
    final r = intel.resultOf('landcover');
    if (r.tiles != null) {
      legend.add(LegendEntry(
        trf('Land cover {year}', {'year': landCoverYear(intel.options)}),
        symbol: LegendSymbol.classes,
        classes: [for (final (name, color) in kLandCoverLegend) (tr(name), color)],
        note: tr('Sentinel-2 10 m (Esri, Impact Observatory). Plantations show as trees.'),
      ));
    }
  }

  final info = <String>[
    '${tr('Coordinate system')}: WGS 84 / Pseudo-Mercator (EPSG:3857)',
    '${tr('Grid')}: ${tr('geographic degrees (WGS 84)')}',
    '${tr('Map centre')}: ${_deg(extent.centreLat, lat: true)}, ${_deg(extent.centreLon, lat: false)}',
    '${tr('Extent')}: ${extent.west.toStringAsFixed(4)}° – ${extent.east.toStringAsFixed(4)}° E/W, '
        '${extent.south.toStringAsFixed(4)}° – ${extent.north.toStringAsFixed(4)}° N/S',
    '${tr('Scale')}: $scale ${trf('on {paper}', {'paper': paper})}',
    '${tr('Issued')}: ${issuedText(now)}',
    '${tr('Made with')}: WanoMaps $kAppVersion',
    tr('For general information. Satellite and model layers are estimates; check important details in the field.'),
  ];

  return PrintSheet(
    layout: layout,
    extent: extent,
    mapImage: mapImage,
    title: title,
    subtitle: trf('Centre {lat}, {lon} · Scale {scale} on {paper}', {
      'lat': _deg(extent.centreLat, lat: true),
      'lon': _deg(extent.centreLon, lat: false),
      'scale': scale,
      'paper': paper,
    }),
    legendTitle: tr('LEGEND'),
    legend: legend,
    infoTitle: tr('MAP INFORMATION'),
    info: info,
    northLabel: tr('NORTH'),
    note: trf('Print at 100% on {paper} · the scale is true along the centre line of the map · coordinates embedded (GeoPDF)', {'paper': paper}),
    credits: '$attribution · ${tr('Map engine')}: MapLibre Native',
  );
}
