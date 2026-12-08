/// Flood & water layers from public, keyless global services, drawn as tiles:
/// - JRC Global Surface Water (EC JRC / Google): where satellites saw water 1984–2021, and how many
///   months of the year water is there (observed history, not a forecast);
/// - GloFAS flood hazard map, 100-year return period (Copernicus EMS / JRC): a MODEL of the area a
///   rare river flood could cover, with its depth — not an observed flood.
///
/// Each layer is read at a tap by matching the tile pixel colour to the provider's colour table
/// (see point_reading.dart). Transparent pixels are "nothing recorded / not modelled", never "safe".
library;

import '../dataset.dart';
import 'gov_maps.dart' show probeGovTiles;

class WaterLayer {
  const WaterLayer({
    required this.def,
    required this.tiles,
    required this.maxZoom,
    required this.legend,
    required this.meaning,
    required this.empty,
    required this.attribution,
    required this.theme,
    required this.color,
  });
  final DatasetDef def;
  final String tiles; // {z}/{x}/{y} or {bbox-epsg-3857} template, 256 px tiles
  final int maxZoom;
  final List<(String, int)> legend; // class, ARGB as it looks on the map (over white)
  final Map<String, String> meaning; // class → what it means on the ground
  final String empty; // what a transparent pixel means (shown under the legend and at a tap)
  final String attribution, theme;
  final int color; // pill colour
  String get id => def.id;
}

const _gsw = 'https://storage.googleapis.com/global-surface-water/tiles2021';
const _gswLicence = 'Free of charge, without restriction of use (Copernicus programme); cite EC JRC / Google';
const _gswUrl = 'https://global-surface-water.appspot.com/';
const _gswLimits = [
  'Seen by Landsat (30 m) only when there was no cloud: short floods under cloud, and water under trees or '
      'tall crops, are often missed. No colour does not mean the place never floods.',
  'Shows the past (1984–2021), not today and not a forecast.',
];

const waterLayers = <WaterLayer>[
  WaterLayer(
    def: DatasetDef(
      id: 'gsw-occurrence',
      name: 'Surface water history 1984–2021 (how often)',
      category: DataCategory.flood,
      kind: DataKind.historical,
      type: DataType.tiles,
      description: 'Where satellites have seen water, and how often: the share of all clear Landsat views from 1984 '
          'to 2021 in which a 30 m pixel was water. Rarely-wet areas next to rivers are places that have flooded or '
          'been waterlogged before. Tap the map to read the percentage.',
      provider: 'EC Joint Research Centre and Google (Global Surface Water v1.4, Pekel et al. 2016)',
      license: _gswLicence,
      coverage: 'Global (land and coasts)',
      resolution: '30 m',
      period: 'March 1984 – December 2021',
      updateFrequency: 'Occasional new versions',
      limitations: _gswLimits,
      sourceUrl: _gswUrl,
    ),
    tiles: '$_gsw/occurrence/{z}/{x}/{y}.png',
    maxZoom: 13,
    legend: [
      ('Water rarely (under 25% of views)', 0xFFFBDFE3),
      ('Water sometimes (25–50%)', 0xFFDB9FC3),
      ('Water often (50–75%)', 0xFF9B60C3),
      ('Water most of the time (75–99%)', 0xFF3C20E3),
      ('Always water (100%)', 0xFF0000FF),
    ],
    meaning: {
      'Water rarely (under 25% of views)': 'Usually dry land that has been seen flooded or waterlogged at times.',
      'Water sometimes (25–50%)': 'Wet in part of the years or seasons: floodplain, swamp edge, shifting river bank.',
      'Water often (50–75%)': 'Wet more often than dry: seasonal lake, swamp, river margin.',
      'Water most of the time (75–99%)': 'Nearly always water: rivers, lakes, ponds that sometimes shrink.',
      'Always water (100%)': 'Permanent water: rivers, lakes, sea.',
    },
    empty: 'No colour: water was never seen here in 1984–2021, or there were no clear views. It does not mean safe from flood.',
    attribution: 'Surface water: EC JRC / Google (Global Surface Water)',
    theme: 'Surface Water History',
    color: 0xFF3C20E3,
  ),
  WaterLayer(
    def: DatasetDef(
      id: 'gsw-seasonality',
      name: 'Surface water months per year (2021)',
      category: DataCategory.flood,
      kind: DataKind.historical,
      type: DataType.tiles,
      description: 'How many months of 2021 each 30 m pixel was water: 12 months is permanent water, a few months is '
          'seasonal water — land that is wet in the rainy season. Tap the map to read the months.',
      provider: 'EC Joint Research Centre and Google (Global Surface Water v1.4, Pekel et al. 2016)',
      license: _gswLicence,
      coverage: 'Global (land and coasts)',
      resolution: '30 m',
      period: 'One year: 2021',
      updateFrequency: 'Occasional new versions',
      limitations: [
        ..._gswLimits,
        'One year only (2021): a wetter or drier year would look different.',
      ],
      sourceUrl: _gswUrl,
    ),
    tiles: '$_gsw/seasonality/{z}/{x}/{y}.png',
    maxZoom: 13,
    legend: [
      ('Water 1–3 months', 0xFF7FB4DF),
      ('Water 4–6 months', 0xFF597ECF),
      ('Water 7–9 months', 0xFF3348BF),
      ('Water 10–11 months', 0xFF1924B4),
      ('Water all 12 months', 0xFF0000AA),
    ],
    meaning: {
      'Water 1–3 months': 'Seasonal water: wet in the rainiest months, dry the rest of the year.',
      'Water 4–6 months': 'Seasonal water for a large part of the year: floodplain, swamp.',
      'Water 7–9 months': 'Water most of the year, dry in the driest months.',
      'Water 10–11 months': 'Almost permanent water.',
      'Water all 12 months': 'Permanent water: rivers, lakes, sea.',
    },
    empty: 'No colour: no water seen here in 2021, or there were no clear views. It does not mean safe from flood.',
    attribution: 'Surface water: EC JRC / Google (Global Surface Water)',
    theme: 'Seasonal Water',
    color: 0xFF597ECF,
  ),
  WaterLayer(
    def: DatasetDef(
      id: 'flood-hazard-100y',
      name: 'River flood hazard, 100-year (model)',
      category: DataCategory.flood,
      kind: DataKind.model,
      type: DataType.tiles,
      description: 'A computer model of the land a rare, large river flood could cover — a flood with a 1% chance '
          'each year — and how deep the water would be. It is a hazard model, not a record of a real flood. '
          'Tap the map to read the modelled depth class.',
      provider: 'Copernicus Emergency Management Service — GloFAS, EC Joint Research Centre (global flood hazard maps)',
      license: 'Copernicus EMS data, free and open with attribution (Copernicus data policy; JRC maps CC BY 4.0)',
      coverage: 'Global, along larger rivers',
      resolution: 'About 90 m grid',
      period: 'Long-term climatology (static map)',
      updateFrequency: 'Rarely updated',
      limitations: [
        'Model, not observation: it shows what could flood in a 100-year event, not what has flooded.',
        'Only larger rivers are modelled. Floods from small streams, heavy local rain, tides or blocked drains are '
            'not included — no colour does not mean safe.',
        'Does not include local dykes, drains or canals, and uses a global elevation model that sees the top of '
            'trees in forest and plantations.',
        'Global scale: use for a first look, not for a site decision. Check local records and the ground.',
      ],
      sourceUrl: 'https://global-flood.emergency.copernicus.eu/',
    ),
    tiles: 'https://ows.globalfloods.eu/glofas-ows/ows.py?service=WMS&version=1.3.0&request=GetMap'
        '&layers=FloodHazard100y&styles=&crs=EPSG:3857&bbox={bbox-epsg-3857}&width=256&height=256'
        '&format=image/png&transparent=true',
    maxZoom: 14,
    // the service's own legend colours (GetLegendGraphic)
    legend: [
      ('Shallow (0.1–1 m)', 0xFFB8DBFF),
      ('Moderate (1–3 m)', 0xFF9ACCFF),
      ('Deep (3–10 m)', 0xFF6799FF),
      ('Very deep (over 10 m)', 0xFF3366FF),
      ('Permanent water body', 0xFF3338FF),
    ],
    meaning: {
      'Shallow (0.1–1 m)': 'Modelled water up to about knee to waist height in a 100-year flood.',
      'Moderate (1–3 m)': 'Modelled water from waist height to well over head height in a 100-year flood.',
      'Deep (3–10 m)': 'Modelled deep water in a 100-year flood: valley floors and low floodplain.',
      'Very deep (over 10 m)': 'Modelled very deep water, mostly in the river channel and deep valleys.',
      'Permanent water body': 'Lake or wide river that is water all the time (not a flood).',
    },
    empty: 'No colour: not in the modelled 100-year flood area of a larger river. Small streams, local rain and tides are not modelled — it does not mean safe.',
    attribution: 'Flood hazard: Copernicus EMS GloFAS / EC JRC (model)',
    theme: 'Flood Hazard (Model)',
    color: 0xFF6799FF,
  ),
];

WaterLayer? waterLayer(String id) => waterLayers.where((w) => w.id == id).firstOrNull;

class WaterConnector implements Connector {
  WaterConnector(this.layer);
  final WaterLayer layer;

  @override
  DatasetDef get def => layer.def;

  @override
  Future<LayerResult> fetch({
    required AreaOfInterest area,
    required TimeWindow window,
    required bool Function() isCancelled,
    bool force = false,
    Map<String, String> options = const {},
  }) async {
    // one zoom-4 tile (over Borneo) shows the server answers; bbox templates are probed over the area
    final probe = layer.tiles.replaceFirst('{z}/{x}/{y}', '4/13/8');
    final problem = await probeGovTiles(probe, area, force: force);
    return LayerResult(
      status: problem == null ? FetchStatus.ok : FetchStatus.error,
      tiles: layer.tiles,
      message: problem ?? '',
    );
  }
}
