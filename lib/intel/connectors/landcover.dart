/// Land cover 10 m: the yearly Sentinel-2 land use / land cover maps by Impact Observatory,
/// Microsoft and Esri (2017–2025), drawn from Esri's public image service. No key.
///
/// Each pixel has one class (water, trees, flooded vegetation, crops, built area, bare ground,
/// snow/ice, clouds, rangeland) predicted by a model from a year of Sentinel-2 images. It is a map
/// of classes, not a photo, and it has errors (see limitations).
library;

import '../dataset.dart';
import 'gov_maps.dart' show probeGovTiles;

const kLandCoverService = 'https://ic.imagery1.arcgis.com/arcgis/rest/services/Sentinel2_10m_LandCover/ImageServer';
const kLandCoverFirstYear = 2017;
const kLandCoverLastYear = 2025;
const kLandCoverMaxZoom = 16;

int landCoverYear(Map<String, String> options) {
  final y = int.tryParse(options['landcover.year'] ?? '') ?? kLandCoverLastYear;
  return y.clamp(kLandCoverFirstYear, kLandCoverLastYear);
}

/// Tile template for one year: the service renders a 256 px PNG for each tile's bounding box.
String landCoverTiles(int year) {
  final from = DateTime.utc(year).millisecondsSinceEpoch;
  final to = DateTime.utc(year + 1).millisecondsSinceEpoch - 1;
  const rule = '%7B%22rasterFunction%22%3A%22Cartographic%20Renderer%20for%20Visualization%20and%20Analysis%22%7D';
  return '$kLandCoverService/exportImage?bbox={bbox-epsg-3857}&bboxSR=3857&imageSR=3857&size=256,256'
      '&format=png&transparent=true&time=$from,$to&renderingRule=$rule&f=image';
}

/// Legend (class, colour) in the service's own cartographic colours.
const kLandCoverLegend = <(String, int)>[
  ('Water', 0xFF1A5BAB),
  ('Trees', 0xFF358221),
  ('Flooded vegetation', 0xFF87D19E),
  ('Crops', 0xFFFFDB5C),
  ('Built area', 0xFFED022A),
  ('Bare ground', 0xFFEDE9E4),
  ('Rangeland', 0xFFEFCFA8),
  ('Clouds (no data)', 0xFFC8C8C8),
];

/// What each class means on the ground (after the provider's class definitions), for the legend.
const kLandCoverMeaning = <String, String>{
  'Water': 'Rivers, lakes, ponds and sea: open water for most of the year.',
  'Trees': 'Tall, dense tree cover: natural forest and also tree plantations such as oil palm, rubber or acacia.',
  'Flooded vegetation': 'Plants mixed with water for most of the year: swamps, mangroves, wet peat areas.',
  'Crops': 'Planted crops lower than trees: rice fields, maize, vegetables, young dryland crops.',
  'Built area': 'Buildings, roads, paved areas, settlements and mills.',
  'Bare ground': 'Little or no plants: open soil, sand, rock, newly cleared land, mines.',
  'Rangeland': 'Open grass and shrubs with few trees: scrub, fallow land, young regrowth.',
  'Clouds (no data)': 'Cloud all year, so the satellite saw nothing: no information, not a land type.',
};

const landCoverDataset = DatasetDef(
  id: 'landcover',
  name: 'Land cover 10 m (Sentinel-2, yearly)',
  category: DataCategory.vegetation,
  kind: DataKind.historical,
  type: DataType.raster,
  description: 'A land cover map: every 10 m pixel is coloured by its class — water, trees, flooded vegetation, '
      'crops, built area, bare ground, rangeland. Made each year from Sentinel-2 images; pick the year to see '
      'change, for example forest that became open land.',
  provider: 'Impact Observatory, Microsoft and Esri (Esri Living Atlas)',
  license: 'Land cover data CC BY 4.0 (Impact Observatory, Microsoft, Esri); service under Esri terms of use',
  coverage: 'Global land',
  resolution: '10 m',
  period: 'One map per year, 2017–2025',
  updateFrequency: 'Yearly (a new year is usually added in the following year)',
  limitations: [
    'Oil palm, rubber and other tree plantations are classed as "Trees" — the map does not separate '
        'plantation from natural forest.',
    'Model prediction from satellite images: individual pixels can be wrong, especially at edges and in '
        'small fields. Check on the ground before using it for a decision.',
    '2017 uses fewer images and is less reliable than 2018 onwards.',
    'Shows the typical state of a year, not today.',
  ],
  sourceUrl: 'https://www.arcgis.com/home/item.html?id=cfcb7609de5f478eb7666240902d4d3d',
);

class LandCoverConnector implements Connector {
  @override
  DatasetDef get def => landCoverDataset;

  @override
  Future<LayerResult> fetch({
    required AreaOfInterest area,
    required TimeWindow window,
    required bool Function() isCancelled,
    bool force = false,
    Map<String, String> options = const {},
  }) async {
    final year = landCoverYear(options);
    final tiles = landCoverTiles(year);
    // Same check as the government maps: an Esri outage reads "no data", not an empty map.
    final problem = await probeGovTiles(tiles, area, force: force);
    return LayerResult(
      status: problem == null ? FetchStatus.ok : FetchStatus.error,
      tiles: tiles,
      validTime: DateTime.utc(year),
      message: problem ?? '',
    );
  }
}
