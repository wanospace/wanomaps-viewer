/// The datasets the app can show today. Only working entries are listed — no placeholders.
/// Adding a dataset = a [DatasetDef] here plus a connector (or a basemap id).
library;

import 'connectors/firms.dart';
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
      name: 'Satellite image 2023 (Sentinel-2 cloudless)',
      category: DataCategory.vegetation,
      kind: DataKind.historical,
      type: DataType.tiles,
      description: 'Cloud-free true-colour mosaic of Sentinel-2 images from 2023. Useful to see land cover '
          'and plantation blocks; not a current image.',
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

/// Datasets fetched by a connector and drawn as overlays.
const overlayDatasets = [firmsDataset];

List<DatasetDef> get allDatasets => [...overlayDatasets, for (final b in basemapDatasets) b.def];

BasemapDataset? basemapDatasetFor(String id) => basemapDatasets.where((b) => b.def.id == id).firstOrNull;
