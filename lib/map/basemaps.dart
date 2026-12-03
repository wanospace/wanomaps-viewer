/// Basemap catalogue. Pure Dart.
///
/// Only sources whose terms allow this use are offered (architecture decision V7):
/// * OpenStreetMap standard tiles — light use under the OSMF tile usage policy, attribution shown.
/// * Sentinel-2 cloudless by EOX — free, no key, ~10 m imagery, CC BY-NC-SA 4.0 (non-commercial).
/// * Esri World Imagery — high-resolution imagery through the user's own ArcGIS Location Platform
///   key (free tier available, commercial use allowed by Esri's terms for keyed access).
/// * A custom XYZ URL the user is entitled to use (company server, licensed provider…).
library;

class BasemapDef {
  const BasemapDef({
    required this.id,
    required this.name,
    required this.subtitle,
    this.tiles,
    this.maxZoom = 19,
    this.attribution = '',
    this.available = true,
    this.unavailableReason = '',
  });

  final String id, name, subtitle, attribution, unavailableReason;
  final String? tiles; // XYZ template; null = no basemap
  final int maxZoom;
  final bool available;

  String get layerId => 'basemap-$id';
}

class BasemapSettings {
  const BasemapSettings({this.esriKey = '', this.customUrl = '', this.customName = ''});
  final String esriKey, customUrl, customName;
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
      subtitle: 'OpenStreetMap · online',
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
    BasemapDef(
      id: 'custom',
      name: s.customName.trim().isEmpty ? 'Custom tiles' : s.customName.trim(),
      subtitle: customOk ? Uri.parse(custom.replaceAll(RegExp(r'[{}]'), '')).host : 'Set an https XYZ URL in Settings',
      tiles: customOk ? custom : null,
      available: customOk,
      unavailableReason: 'Set an https://…/{z}/{x}/{y} URL in Settings.',
    ),
    const BasemapDef(id: kNoBasemap, name: 'None (offline)', subtitle: 'Only your project and imported data'),
  ];
}
