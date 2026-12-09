/// The datasets the app can show today. Only working entries are listed — no placeholders.
/// Adding a dataset = a [DatasetDef] here plus a connector (or a basemap id).
library;

import 'connectors/chirps.dart';
import 'connectors/firms.dart';
import 'connectors/gov_maps.dart';
import 'connectors/landcover.dart';
import 'connectors/rain.dart';
import 'connectors/water.dart';
import 'dataset.dart';

/// Reference layers that already exist as basemaps; activating one switches the basemap.
class BasemapDataset {
  const BasemapDataset(this.def, this.basemapId);
  final DatasetDef def;
  final String basemapId;
}

const basemapDatasets = [
  BasemapDataset(
    DatasetDef(
      id: 'bm-terrain',
      name: 'Hillshade (relief)',
      category: DataCategory.terrain,
      kind: DataKind.reference,
      type: DataType.tiles,
      description: 'Relief shading computed on the phone from a global elevation model. Shows ridges, '
          'valleys and drainage lines.',
      provider: 'Terrain Tiles on AWS (Mapzen; SRTM, GMTED, ETOPO1 and others)',
      license: 'Open data with attribution (AWS Open Data Registry)',
      coverage: 'Global',
      resolution: '~30 m (SRTM) in Kalimantan; coarser at low zoom',
      period: 'Static (SRTM 2000 and later sources)',
      updateFrequency: 'Not updated',
      limitations: [
        'SRTM measures the top of the vegetation canopy in forest and plantations, not the ground.',
        'Hillshade is a visual derivative — not slope or flood information.',
      ],
      sourceUrl: 'https://registry.opendata.aws/terrain-tiles/',
    ),
    'terrain',
  ),
  BasemapDataset(
    DatasetDef(
      id: 'bm-topo',
      name: 'Topographic map (contours)',
      category: DataCategory.terrain,
      kind: DataKind.reference,
      type: DataType.tiles,
      description: 'OpenStreetMap data with contour lines and relief.',
      provider: 'OpenTopoMap',
      license: 'Map data ODbL (OpenStreetMap), style CC-BY-SA',
      coverage: 'Global',
      resolution: 'Up to zoom 17',
      period: 'Current OSM data',
      updateFrequency: 'Irregular',
      limitations: ['Light use only (volunteer server).', 'OSM coverage in remote Kalimantan areas can be incomplete.'],
      sourceUrl: 'https://opentopomap.org/about',
    ),
    'topo',
  ),
  BasemapDataset(
    DatasetDef(
      id: 'bm-s2',
      name: 'Satellite photo 2023 (Sentinel-2 cloudless)',
      category: DataCategory.imagery,
      kind: DataKind.historical,
      type: DataType.tiles,
      description: 'Cloud-free true-colour photo mosaic of Sentinel-2 images from 2023 — the same picture as the '
          '"Satellite" basemap. Useful to recognise plantation blocks, roads and rivers. It is a photo, not a land '
          'cover map (no classes) and not a current image; for classes use "Land cover 10 m".',
      provider: 'EOX IT Services (contains modified Copernicus Sentinel data 2023)',
      license: 'CC BY-NC-SA 4.0 — non-commercial use',
      coverage: 'Global',
      resolution: '~10 m',
      period: '2023 mosaic',
      updateFrequency: 'Yearly mosaic',
      limitations: ['Not current: changes after 2023 are not visible.', 'Non-commercial licence.'],
      sourceUrl: 'https://s2maps.eu',
    ),
    's2',
  ),
];

/// Datasets fetched by a connector and drawn as overlays (points or raster tiles).
final overlayDatasets = [firmsDataset, rainDataset, chirpsDataset, landCoverDataset,
  for (final w in waterLayers) w.def, for (final g in govLayers) g.def];

/// Raster overlays, bottom → top, with the zoom up to which the provider has tiles and the credit.
final rasterOverlays = <(String id, int maxZoom, String attribution)>[
  ('landcover', kLandCoverMaxZoom, 'Land cover: Impact Observatory, Microsoft, Esri (CC BY 4.0)'),
  ('chirps', 0, 'Monthly rainfall: CHIRPS v3, Climate Hazards Center UCSB'), // one picture, not tiles
  for (final w in waterLayers) (w.id, w.maxZoom, w.attribution),
  // government thematic maps above the full-cover rasters, boundaries on top
  for (final g in govLayers) (g.id, 18, g.attribution),
  ('rain', kImergMaxZoom, 'Rain: NASA GPM IMERG / GIBS'),
];

/// Option key: the data layer is drawn below the user's own maps (project layers, imported files).
String belowMapsKey(String id) => '$id.below';

/// Whether data layer [id] is drawn below the user's own maps: yes unless moved on top, so a full-cover
/// raster (rainfall, land cover) never hides the project and imported files.
bool rasterBelowMaps(Map<String, String> options, String id) => options[belowMapsKey(id)] != 'off';

/// Lowest zoom at which a raster overlay is requested (some services draw nothing below it).
int rasterMinZoom(String id) => govLayer(id)?.minZoom ?? 0;

/// Tile size of a raster overlay (government maps use larger tiles).
int rasterTileSize(String id) => govLayer(id) != null ? kGovTileSize : 256;

/// Not map layers: values for one place, opened from the catalogue.
// shortcut: weather left Map intelligence for its own tab (its forecast is for one place, not a map layer)
const pointDatasets = <DatasetDef>[];

List<DatasetDef> get allDatasets => [...overlayDatasets, ...pointDatasets, for (final b in basemapDatasets) b.def];

BasemapDataset? basemapDatasetFor(String id) => basemapDatasets.where((b) => b.def.id == id).firstOrNull;
