/// Basemap providers. Pure Dart.
///
/// Only sources whose terms allow this use are offered (architecture decision V7). Adding a
/// provider = adding one [BasemapDef] to [basemapCatalogue]:
/// * OpenStreetMap standard tiles — light use under the OSMF tile usage policy, attribution shown.
/// * Sentinel-2 cloudless by EOX — free, no key, ~10 m imagery, CC BY-NC-SA 4.0 (non-commercial).
/// * Esri World Imagery — high-resolution imagery through the user's own ArcGIS Location Platform key.
/// * Terrain — hillshade computed on the phone from Terrain Tiles on AWS (Mapzen terrarium DEM,
///   AWS Open Data; attribution to Mapzen and the data sources).
/// * OpenTopoMap — topographic map, CC-BY-SA, light use with attribution.
/// * A custom XYZ URL the user is entitled to use (company server, licensed provider…).
/// * Offline raster MBTiles files the user opened in the Library.
library;

enum BasemapKind { raster, hillshade, none }

class BasemapDef {
  const BasemapDef({
    required this.id,
    required this.name,
    required this.subtitle,
    this.kind = BasemapKind.raster,
    this.tiles,
    this.url,
    this.minZoom = 0,
    this.maxZoom = 19,
    this.attribution = '',
    this.available = true,
    this.unavailableReason = '',
    this.online = true,
    this.group = 'Online',
  });

  final String id, name, subtitle, attribution, unavailableReason, group;
  final BasemapKind kind;
  final String? tiles; // XYZ template
  final String? url; // TileJSON-style url (mbtiles://…)
  final int minZoom, maxZoom;
  final bool available, online;

  String get layerId => 'basemap-$id';
  bool get hasSource => tiles != null || url != null;

  /// Host checked for the online/offline indicator.
  String? get host => online && tiles != null ? Uri.tryParse(tiles!.replaceAll(RegExp(r'[{}]'), ''))?.host : null;
}

/// An offline raster basemap the user opened (MBTiles).
class OfflineBasemap {
  const OfflineBasemap({required this.id, required this.name, required this.path, this.minZoom = 0, this.maxZoom = 18, this.attribution = ''});
  final String id, name, path, attribution;
  final int minZoom, maxZoom;
}

class BasemapSettings {
  const BasemapSettings({this.esriKey = '', this.customUrl = '', this.customName = '', this.offline = const []});
  final String esriKey, customUrl, customName;
  final List<OfflineBasemap> offline;
}

const kNoBasemap = 'none';
const kDefaultBasemap = 'osm';

List<BasemapDef> basemapCatalogue(BasemapSettings s) {
  final custom = s.customUrl.trim();
  final customOk = custom.startsWith('https://') && custom.contains('{z}') && custom.contains('{x}') && custom.contains('{y}');
  return [
    const BasemapDef(
      id: 'osm',
      name: 'Street map',
      subtitle: 'OpenStreetMap',
      tiles: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      attribution: '© OpenStreetMap contributors',
    ),
    const BasemapDef(
      id: 's2',
      name: 'Satellite (Sentinel-2)',
      subtitle: 'Free · ~10 m · cloudless 2023 · non-commercial',
      tiles: 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2023_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg',
      maxZoom: 15,
      attribution: 'Sentinel-2 cloudless – s2maps.eu by EOX IT Services GmbH (contains modified Copernicus Sentinel data 2023)',
    ),
    BasemapDef(
      id: 'esri',
      name: 'Satellite HD (Esri)',
      subtitle: s.esriKey.isEmpty ? 'Needs your ArcGIS key — add it in Settings' : 'High resolution · your ArcGIS key',
      tiles: s.esriKey.isEmpty
          ? null
          : 'https://ibasemaps-api.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
              '?token=${Uri.encodeQueryComponent(s.esriKey.trim())}',
      attribution: 'Esri, Maxar, Earthstar Geographics, and the GIS User Community',
      available: s.esriKey.isNotEmpty,
      unavailableReason: 'Add an ArcGIS Location Platform API key in Settings.',
    ),
    const BasemapDef(
      id: 'terrain',
      name: 'Terrain',
      subtitle: 'Relief shading · elevation data from AWS Terrain Tiles',
      kind: BasemapKind.hillshade,
      tiles: 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png',
      maxZoom: 15,
      attribution: 'Terrain Tiles: Mapzen, SRTM, GMTED, ETOPO1, and others (AWS Open Data)',
    ),
    const BasemapDef(
      id: 'topo',
      name: 'Topographic',
      subtitle: 'OpenTopoMap · contours and relief',
      tiles: 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
      maxZoom: 17,
      attribution: 'Map data © OpenStreetMap contributors, SRTM · style © OpenTopoMap (CC-BY-SA)',
    ),
    BasemapDef(
      id: 'custom',
      name: s.customName.trim().isEmpty ? 'Custom tiles' : s.customName.trim(),
      subtitle: customOk ? Uri.parse(custom.replaceAll(RegExp(r'[{}]'), '')).host : 'Set an https XYZ URL in Settings',
      tiles: customOk ? custom : null,
      available: customOk,
      unavailableReason: 'Set an https://…/{z}/{x}/{y} URL in Settings.',
    ),
    for (final o in s.offline)
      BasemapDef(
        id: 'offline-${o.id}',
        name: o.name,
        subtitle: 'Offline · zoom ${o.minZoom}–${o.maxZoom}',
        url: 'mbtiles://${Uri.file(o.path).path}',
        minZoom: o.minZoom,
        maxZoom: o.maxZoom,
        attribution: o.attribution,
        online: false,
        group: 'Offline',
      ),
    const BasemapDef(
      id: kNoBasemap,
      name: 'None',
      subtitle: 'Only your project and data — works offline',
      kind: BasemapKind.none,
      online: false,
      group: 'Offline',
    ),
  ];
}
