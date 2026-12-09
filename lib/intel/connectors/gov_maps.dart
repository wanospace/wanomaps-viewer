/// Indonesian government thematic maps: BIG "Satu Peta" (ArcGIS REST MapServer) and KLHK SIGAP
/// Kehutanan (GeoServer WMS). Public services, no key. The app draws the services' own map images
/// as tiles and asks the service what is under a tapped point (ArcGIS identify / WMS GetFeatureInfo),
/// so attributes are always the official record.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../dataset.dart';
import '../http_cache.dart' show kIntelUserAgent;

const kSatuPeta = 'https://kspservices.big.go.id/satupeta/rest/services/PUBLIK';
/// Ditjen Planologi Kehutanan geoportal (the maps behind SIGAP's interactive map).
const kPlanologi = 'https://geoportal.planologi.kehutanan.go.id/server/rest/services/Peta_Interaktif_2026';
const kSigapWms = 'https://sigap.kehutanan.go.id/sigap-forge-2026/geoserver/ows';

enum GovService { arcgis, wms }

/// Pixel size of a government map tile (MapLibre tileSize and requested image size).
const kGovTileSize = 512;

class GovLayer {
  const GovLayer({
    required this.def,
    required this.service,
    required this.url,
    required this.layers,
    required this.legend,
    required this.fields,
    required this.attribution,
    required this.theme,
    this.sld,
    this.sldLabels,
    this.dynamic,
    this.labelField,
    this.minZoom = 0,
    this.outline = false,
  });

  final DatasetDef def;
  final GovService service;
  final String url; // MapServer URL, or the WMS endpoint
  final String layers; // ArcGIS layer ids "16" / "27,50", or WMS layer name
  final String? sld; // WMS: style sent with the request (the service's default style is unusable)
  final String? sldLabels; // WMS: the same style with company names drawn by the server
  /// ArcGIS: `dynamicLayers` JSON drawn by the server, without / with company names. Several parts
  /// when one request would be too long for the server (it refuses URLs over about 8,000 characters):
  /// each part is drawn as its own tile layer.
  final List<String> Function(bool labels)? dynamic;
  final String? labelField; // attribute shown as a label on the map (company name); null: no labels
  final List<(String, int)> legend; // class label, ARGB
  final bool outline; // legend draws outlines (boundaries without fill)
  final Map<String, String> fields; // attribute → label, in the order shown on tap
  final String attribution;
  final String theme; // short name for the print title, e.g. "Aquifer Productivity"
  final int minZoom; // the service draws nothing useful below this zoom

  String get id => def.id;

  /// Option key for showing company names on the map.
  String get labelsKey => '$id.labels';

  /// MapLibre raster tile template ({bbox-epsg-3857} is filled in by the map). Tiles are 512 px
  /// (see [kGovTileSize]): fewer requests to slow servers and fewer labels near tile edges.
  String get tiles => tilesFor(labels: false);

  String tilesFor({required bool labels}) {
    final withLabels = labels && labelField != null;
    const px = kGovTileSize;
    switch (service) {
      case GovService.arcgis:
        final base = '$url/export?bbox={bbox-epsg-3857}&bboxSR=3857&imageSR=3857&size=$px,$px&format=png32&transparent=true&f=image';
        final dyn = dynamic;
        if (dyn == null) return '$base&layers=show:$layers';
        return [for (final part in dyn(withLabels)) '$base&dynamicLayers=${Uri.encodeQueryComponent(part)}'].join('\n');
      case GovService.wms:
        final style = withLabels ? (sldLabels ?? sld) : sld;
        return '$url?service=WMS&version=1.1.1&request=GetMap&layers=$layers&styles=&srs=EPSG:3857'
            '&bbox={bbox-epsg-3857}&width=$px&height=$px&format=image/png&transparent=true'
            '${style == null ? '' : '&SLD_BODY=${Uri.encodeQueryComponent(style)}'}';
    }
  }

  /// Request for the features under [lon], [lat] at map zoom [zoom] (a few pixels of tolerance).
  Uri identifyUri(double lon, double lat, double zoom) {
    final degPerPx = 360 / (256 * math.pow(2, zoom.clamp(3, 20)));
    switch (service) {
      case GovService.arcgis:
        final d = degPerPx * 128;
        return Uri.parse('$url/identify?geometry=$lon,$lat&geometryType=esriGeometryPoint&sr=4326'
            '&layers=all:$layers&tolerance=3&mapExtent=${lon - d},${lat - d},${lon + d},${lat + d}'
            '&imageDisplay=256,256,96&returnGeometry=false&f=json');
      case GovService.wms:
        const r = 6378137.0;
        final x = lon * math.pi / 180 * r;
        final y = r * math.log(math.tan(math.pi / 4 + lat * math.pi / 360));
        final m = degPerPx * math.pi / 180 * r * 50; // 101 px box around the point
        return Uri.parse('$url?service=WMS&version=1.1.1&request=GetFeatureInfo&layers=$layers&query_layers=$layers'
            '&styles=&srs=EPSG:3857&bbox=${x - m},${y - m},${x + m},${y + m}&width=101&height=101&x=50&y=50'
            '&info_format=application/json&feature_count=5');
    }
  }
}

/// Attribute rows (label, value) of the features in an identify / GetFeatureInfo answer, with
/// only the [fields] of the layer, empty values left out.
List<List<(String, String)>> parseGovFeatures(GovLayer l, String body) {
  final j = jsonDecode(body);
  final raw = <Map>[
    if (j is Map && j['results'] is List)
      for (final r in j['results'] as List)
        if (r is Map && r['attributes'] is Map) r['attributes'] as Map,
    if (j is Map && j['features'] is List)
      for (final f in j['features'] as List)
        if (f is Map && f['properties'] is Map) f['properties'] as Map,
  ];
  final out = <List<(String, String)>>[];
  for (final a in raw) {
    final rows = <(String, String)>[];
    for (final e in l.fields.entries) {
      var v = a[e.key];
      if (v == null) continue;
      var s = '$v'.trim();
      if (s.isEmpty || s == '-' || s == 'Null' || s == 'null' || s == ' ') continue;
      if (RegExp(r'^\d{4}-\d{2}-\d{2}T00:00:00Z?$').hasMatch(s)) s = s.substring(0, 10);
      rows.add((e.value, s));
    }
    if (rows.isNotEmpty && !out.any((o) => o.toString() == rows.toString())) out.add(rows);
  }
  return out;
}

final _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 15)
  ..userAgent = kIntelUserAgent;

/// What the service says is under the point. Empty list: nothing of this layer there.
Future<List<List<(String, String)>>> govIdentify(GovLayer l, double lon, double lat, double zoom) async {
  final req = await _client.getUrl(l.identifyUri(lon, lat, zoom));
  final res = await req.close().timeout(const Duration(seconds: 25));
  final body = await res.transform(utf8.decoder).join();
  if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
  return parseGovFeatures(l, body);
}

class GovConnector implements Connector {
  GovConnector(this.layer);
  final GovLayer layer;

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
    final tiles = layer.tilesFor(labels: options[layer.labelsKey] != 'off');
    // The map draws the tiles itself and shows nothing when the server fails. Ask the server for one
    // small map image first, so a failure reads "no data", never as an empty (safe-looking) area.
    final problem = await probeGovTiles(tiles, area, force: force);
    if (problem == null) return LayerResult(status: FetchStatus.ok, tiles: tiles, fetchedAt: DateTime.now());
    // keep the tiles: the server may answer again for the next tiles
    return LayerResult(status: FetchStatus.error, tiles: tiles, message: problem);
  }
}

/// Reasons shown when a government map server fails (English keys, translated in the UI).
const kGovOffline = 'No internet connection: only map tiles seen before are shown.';
const kGovNoAnswer = 'The data provider is not answering. If your internet works, the problem is on their side: try again later. Until then the map can be empty where this data exists.';
const kGovRefused = 'The server refused the map request: the map can be empty where this data exists.';

/// One HTTP GET of a probe image: (status code, content type). Replaceable in tests.
Future<(int, String?)> Function(Uri) govProbeGet = (uri) async {
  final req = await _client.getUrl(uri);
  final res = await req.close().timeout(const Duration(seconds: 20));
  await res.drain<void>();
  return (res.statusCode, res.headers.contentType?.mimeType);
};

final _probeOk = <String, DateTime>{};
const _probeOkFor = Duration(minutes: 10);

/// Small Web Mercator box (about 5 km) at the centre of [area], in tile-template order.
String probeBbox(AreaOfInterest area) {
  const r = 6378137.0;
  final lon = (area.west + area.east) / 2, lat = (area.south + area.north) / 2;
  final x = lon * math.pi / 180 * r;
  final y = r * math.log(math.tan(math.pi / 4 + lat * math.pi / 360));
  const h = 2500.0;
  return '${x - h},${y - h},${x + h},${y + h}';
}

/// Asks the server for one map image per part of [tiles]. Null when every part answers with an
/// image; otherwise the reason to show. A server that answered recently is not asked again for
/// 10 minutes unless [force].
Future<String?> probeGovTiles(String tiles, AreaOfInterest area, {bool force = false}) async {
  final bbox = probeBbox(area);
  for (final t in tiles.split('\n')) {
    final seen = _probeOk[t];
    if (!force && seen != null && DateTime.now().difference(seen) < _probeOkFor) continue;
    final (int, String?) answer;
    try {
      answer = await govProbeGet(Uri.parse(t.replaceAll('{bbox-epsg-3857}', bbox)));
    } on SocketException {
      return kGovOffline;
    } on Object {
      return kGovNoAnswer; // timeout, TLS, broken answer
    }
    final (status, type) = answer;
    // ArcGIS and GeoServer report errors as JSON / XML / HTML, sometimes with HTTP 200
    if (status != 200 || type == null || !type.startsWith('image/')) return kGovRefused;
    _probeOk[t] = DateTime.now();
  }
  return null;
}

/// Forgets which servers answered (tests).
void resetGovProbes() => _probeOk.clear();

String _polySld(String layer, String field, List<(String, String, String)> rules, {String? elseFill, String? label, String labelColor = '#222222'}) {
  String sym(String fill, String stroke) => '<PolygonSymbolizer><Fill><CssParameter name="fill">$fill</CssParameter>'
      '<CssParameter name="fill-opacity">0.5</CssParameter></Fill><Stroke><CssParameter name="stroke">$stroke</CssParameter>'
      '<CssParameter name="stroke-width">0.8</CssParameter></Stroke></PolygonSymbolizer>';
  final b = StringBuffer('<StyledLayerDescriptor version="1.0.0" xmlns="http://www.opengis.net/sld" '
      'xmlns:ogc="http://www.opengis.net/ogc"><NamedLayer><Name>$layer</Name><UserStyle><FeatureTypeStyle>');
  for (final (like, fill, stroke) in rules) {
    b.write('<Rule><ogc:Filter><ogc:PropertyIsLike wildCard="*" singleChar="." escape="!"><ogc:PropertyName>$field'
        '</ogc:PropertyName><ogc:Literal>$like</ogc:Literal></ogc:PropertyIsLike></ogc:Filter>${sym(fill, stroke)}</Rule>');
  }
  if (elseFill != null) b.write('<Rule><ElseFilter/>${sym(elseFill, '#555555')}</Rule>');
  b.write('</FeatureTypeStyle>');
  if (label != null) {
    // A second pass so names are drawn above every polygon. GeoServer leaves out a name that
    // would be cut by the tile edge.
    b.write('<FeatureTypeStyle><Rule><TextSymbolizer><Label><ogc:PropertyName>$label</ogc:PropertyName></Label>'
        '<Font><CssParameter name="font-family">SansSerif</CssParameter><CssParameter name="font-size">10</CssParameter>'
        '<CssParameter name="font-weight">bold</CssParameter></Font><LabelPlacement><PointPlacement><AnchorPoint>'
        '<AnchorPointX>0.5</AnchorPointX><AnchorPointY>0.5</AnchorPointY></AnchorPoint></PointPlacement></LabelPlacement>'
        '<Halo><Radius>1.5</Radius><Fill><CssParameter name="fill">#FFFFFF</CssParameter></Fill></Halo>'
        '<Fill><CssParameter name="fill">$labelColor</CssParameter></Fill><VendorOption name="autoWrap">110</VendorOption>'
        '<VendorOption name="maxDisplacement">60</VendorOption><VendorOption name="goodnessOfFit">0.3</VendorOption>'
        '</TextSymbolizer></Rule></FeatureTypeStyle>');
  }
  b.write('</UserStyle></NamedLayer></StyledLayerDescriptor>');
  return b.toString();
}

List<int> _rgba(int argb, [int alpha = 255]) => [(argb >> 16) & 255, (argb >> 8) & 255, argb & 255, alpha];

/// ArcGIS `dynamicLayers`: the server draws [ids] with our own symbols, and with [labelField] as a
/// label when [labels] is true.
String _arcDynamic(List<(List<int> ids, Map<String, Object?> symbol)> groups,
    {required bool labels, String? labelField, Map<int, String> labelFieldOf = const {}, int labelColor = 0xFF222222}) {
  final out = <Map<String, Object?>>[];
  for (final (ids, symbol) in groups) {
    for (final id in ids) {
      // the server answers with an empty picture for the whole request if a field is missing in
      // one layer, so layers that name the company differently get their own field
      final field = labelFieldOf[id] ?? labelField;
      out.add({
        'id': id,
        'source': {'type': 'mapLayer', 'mapLayerId': id},
        'drawingInfo': {
          'renderer': {'type': 'simple', 'symbol': symbol},
          'showLabels': labels && field != null,
          if (labels && field != null)
            'labelingInfo': [
              {
                'labelExpression': '[$field]',
                'labelPlacement': 'esriServerPolygonPlacementAlwaysHorizontal',
                'useCodedValues': false,
                'symbol': {
                  'type': 'esriTS',
                  'color': _rgba(labelColor),
                  'haloSize': 1.5,
                  'haloColor': [255, 255, 255, 230],
                  'font': {'family': 'Arial', 'size': 8, 'weight': 'bold'},
                },
              },
            ],
        },
      });
    }
  }
  return jsonEncode(out);
}

Map<String, Object?> _outline(int argb, double width) => {
      'type': 'esriSFS',
      'style': 'esriSFSNull',
      'outline': {'type': 'esriSLS', 'style': 'esriSLSSolid', 'color': _rgba(argb), 'width': width},
    };

Map<String, Object?> _fill(int argb, int outlineArgb) => {
      'type': 'esriSFS',
      'style': 'esriSFSSolid',
      'color': _rgba(argb, 115),
      'outline': {'type': 'esriSLS', 'style': 'esriSLSSolid', 'color': _rgba(outlineArgb), 'width': 0.8},
    };

/// Oil palm regency layers that name the company in another field than `nama_prsh`.
const _palmNameField = {38: 'nama_perus', 48: 'name_obj', 49: 'name_obj'};

const _pbphRules = [
  ('*HT*', '#7CB342', '#33691E'),
  ('*HA*', '#1E88E5', '#0D47A1'),
];

const _satuPetaLicence = 'Public government data (Kebijakan Satu Peta, BIG); cite the source. Not a legal document.';
const _planologiLicence = 'Public government data (Kementerian Kehutanan, Ditjen Planologi Kehutanan); cite the source. Not a legal document.';
const _sigapLicence = 'Public government data (KLHK SIGAP); cite the source. Not a legal document.';

/// Every government layer the app knows, including paused ones (tests use this).
final allGovLayers = <GovLayer>[
  GovLayer(
    def: const DatasetDef(
      id: 'hydro-prod',
      name: 'Aquifer productivity (hydrogeology)',
      category: DataCategory.geology,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'How much groundwater the ground can give: productive aquifers, small or local aquifers, and areas '
          'where groundwater is scarce. Tap the map to read the aquifer system, transmissivity and typical well yield.',
      provider: 'Badan Geologi via BIG Satu Peta (Peta Hidrogeologi Produktivitas Akuifer)',
      license: _satuPetaLicence,
      coverage: 'Indonesia',
      resolution: 'Regional map (about 1:250,000)',
      period: 'Compiled hydrogeological map',
      updateFrequency: 'Rarely updated',
      limitations: [
        'Regional scale: a boundary can be off by hundreds of metres. Not for siting a single well.',
        'Some classes are drawn with hatching on the original map and show as dark areas here; tap to read them.',
        'The government server can be slow; tiles may take a few seconds.',
      ],
      sourceUrl: 'https://tanahair.indonesia.go.id',
    ),
    service: GovService.arcgis,
    url: '$kSatuPeta/SUMBER_DAYA_ALAM_DAN_LINGKUNGAN/MapServer',
    layers: '16',
    legend: const [
      ('Productive, medium', 0xFF3355B5),
      ('Productive, medium, widespread', 0xFF4A64C2),
      ('Small aquifer, locally significant', 0xFF7986D9),
      ('Small aquifer over a productive one', 0xFF979FE6),
      ('Small aquifer over productive limestone', 0xFFD6D6FF),
      ('Scarce groundwater', 0xFFFFEBAF),
      ('High productivity (hatched on the source map)', 0xFF000000),
      ('No information', 0xFFCCCCCC),
    ],
    fields: const {
      'prod': 'Productivity',
      'sys_aq': 'Aquifer system',
      'keterusan': 'Transmissivity',
      'debit': 'Well yield',
      'pulau': 'Island',
    },
    attribution: 'Hydrogeology: Badan Geologi / BIG Satu Peta',
    theme: 'Aquifer Productivity',
  ),
  GovLayer(
    def: const DatasetDef(
      id: 'hydro-litho',
      name: 'Aquifer lithology (hydrogeology)',
      category: DataCategory.geology,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'The rock and sediment the groundwater sits in: loose deposits, sandstone, limestone, volcanic, '
          'igneous and metamorphic rock. Tap the map to read the lithology, permeability and age.',
      provider: 'Badan Geologi via BIG Satu Peta (Peta Hidrogeologi Litologi Akuifer)',
      license: _satuPetaLicence,
      coverage: 'Indonesia',
      resolution: 'Regional map (about 1:250,000)',
      period: 'Compiled hydrogeological map',
      updateFrequency: 'Rarely updated',
      limitations: [
        'Regional scale: a boundary can be off by hundreds of metres.',
        'The government server can be slow; tiles may take a few seconds.',
      ],
      sourceUrl: 'https://tanahair.indonesia.go.id',
    ),
    service: GovService.arcgis,
    url: '$kSatuPeta/SUMBER_DAYA_ALAM_DAN_LINGKUNGAN/MapServer',
    layers: '15',
    legend: const [
      ('Loose deposits', 0xFF3DE370),
      ('Sand', 0xFF228B22),
      ('Sandstone', 0xFFE6E600),
      ('Solid rock', 0xFF55FF00),
      ('Solid rock and limestone', 0xFFE64C00),
      ('Limestone', 0xFF894465),
      ('Reef limestone', 0xFFD7B09E),
      ('Volcanic rock', 0xFF73DFFF),
      ('Igneous rock', 0xFF737300),
      ('Metamorphic rock', 0xFFFF73DF),
      ('Ultramafic complex', 0xFF4A4D78),
    ],
    fields: const {
      'litologi': 'Lithology',
      'kelulusan': 'Permeability',
      'umur': 'Age',
      'deskripsi': 'Description',
    },
    attribution: 'Hydrogeology: Badan Geologi / BIG Satu Peta',
    theme: 'Aquifer Lithology',
  ),
  GovLayer(
    def: const DatasetDef(
      id: 'pippib',
      name: 'PIPPIB 2026 period II (no new permits)',
      category: DataCategory.permits,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'The Indicative Map for the Suspension of New Permits (PIPPIB): primary natural forest, peatland and '
          'conservation/protection forest where no new permits are issued. Tap an area to read its category, the '
          'clarification route and the decree.',
      provider: 'Kementerian Kehutanan, Ditjen Planologi Kehutanan (geoportal, PIPPIB_2026_II_AR_250K)',
      license: _planologiLicence,
      coverage: 'Indonesia',
      resolution: '1:250,000',
      period: '2026 period II (Kepmen Kehutanan No. 9336 Tahun 2026)',
      updateFrequency: 'Twice a year (new period)',
      limitations: [
        'Indicative map at 1:250,000 — boundaries are approximate; the decree and its attachments are the legal reference.',
        'Drawn from zoom level 5.',
      ],
      sourceUrl: 'https://sigap.kehutanan.go.id',
    ),
    service: GovService.arcgis,
    url: '$kPlanologi/PIPPIB_AR_250K/MapServer',
    layers: '0',
    dynamic: (_) => [
      jsonEncode([
        {
          'id': 0,
          'source': {'type': 'mapLayer', 'mapLayerId': 0},
          'drawingInfo': {
            'renderer': {
              'type': 'uniqueValue',
              'field1': 'PIPPIB',
              'uniqueValueInfos': [
                {'value': 'PIPPIB GAMBUT', 'symbol': _fill(0xFFE17F7F, 0xFFB23B3B)},
                {'value': 'PIPPIB PRIMER', 'symbol': _fill(0xFF2E7D32, 0xFF1B5E20)},
                {'value': 'PIPPIB KAWASAN', 'symbol': _fill(0xFF00A884, 0xFF00695C)},
              ],
            },
          },
        },
      ]),
    ],
    minZoom: 5,
    legend: const [
      ('Peatland', 0xFFE17F7F),
      ('Primary natural forest', 0xFF2E7D32),
      ('Conservation and protection forest', 0xFF00A884),
    ],
    // identify answers with the field aliases
    fields: const {
      'Kategori PIPPIB': 'Category',
      'Indikasi Areal': 'Indication',
      'Mekanisme Klarifikasi': 'Clarification',
      'Catatan': 'Legal basis',
    },
    attribution: 'PIPPIB 2026-II: Kementerian Kehutanan (Planologi)',
    theme: 'PIPPIB',
  ),
  GovLayer(
    def: const DatasetDef(
      id: 'pbph',
      name: 'Forest concessions PBPH (HTI / HPH)',
      category: DataCategory.permits,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'Forest utilisation permits (PBPH): plantation forest (formerly HTI) and natural forest (formerly HPH) '
          'concessions with company, decree and area. Tap a concession to read its record. Zoom in to see it.',
      provider: 'Kementerian Kehutanan / KLHK via SIGAP (pbph_ar_50k, September 2024)',
      license: _sigapLicence,
      coverage: 'Indonesia',
      resolution: '1:50,000',
      period: 'Status September 2024',
      updateFrequency: 'Irregular (new editions by date)',
      limitations: [
        'Status of September 2024: permits issued, changed or revoked later are not shown. The newer May 2026 edition '
            'on SIGAP does not draw yet and will be used once it does.',
        'Boundaries are indicative; the permit decree is the legal reference.',
        'Drawn from zoom level 8.',
      ],
      sourceUrl: 'https://sigap.kehutanan.go.id',
    ),
    service: GovService.wms,
    url: kSigapWms,
    layers: 'pbph_ar_50k_0924',
    sld: _polySld('pbph_ar_50k_0924', 'sk_awal', _pbphRules, elseFill: '#FB8C00'),
    sldLabels: _polySld('pbph_ar_50k_0924', 'sk_awal', _pbphRules, elseFill: '#FB8C00', label: 'namobj', labelColor: '#1B3A0B'),
    labelField: 'namobj',
    minZoom: 8,
    legend: const [
      ('Plantation forest (HTI)', 0xFF7CB342),
      ('Natural forest (HPH)', 0xFF1E88E5),
      ('Other (e.g. ecosystem restoration)', 0xFFFB8C00),
    ],
    fields: const {
      'namobj': 'Company',
      'jenis': 'Permit type',
      'sk_awal': 'Original permit',
      'no_sk': 'Decree no.',
      'tgl_sk': 'Decree date',
      'lssk': 'Area in decree (ha)',
      'stat_izin': 'Status',
    },
    attribution: 'PBPH: KLHK SIGAP',
    theme: 'Forest Concessions',
  ),
  GovLayer(
    def: const DatasetDef(
      id: 'iup-mining',
      name: 'Mining permit areas (WIUP)',
      category: DataCategory.permits,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'Mining business permit areas (IUP) with operator, commodity, stage, area and validity. Tap an area '
          'to read its record.',
      provider: 'Kementerian ESDM via BIG Satu Peta (Peta Wilayah Izin Usaha Pertambangan)',
      license: _satuPetaLicence,
      coverage: 'Indonesia',
      resolution: 'Permit boundaries',
      period: 'Edition in Satu Peta (dates shown on tap)',
      updateFrequency: 'Irregular',
      limitations: [
        'May not include the newest permits or revocations; check MODI/ESDM for the current status.',
        'Boundaries only (no fill), so the land underneath stays visible.',
      ],
      sourceUrl: 'https://tanahair.indonesia.go.id',
    ),
    service: GovService.arcgis,
    url: '$kSatuPeta/PERIZINAN_DAN_PERTANAHAN/MapServer',
    layers: '4',
    dynamic: (labels) => [_arcDynamic([([4], _outline(0xFFA900E6, 1.5))], labels: labels, labelField: 'nmoprt', labelColor: 0xFF3C005A)],
    labelField: 'nmoprt',
    outline: true,
    legend: const [('Mining permit boundary', 0xFFA900E6)],
    fields: const {
      'nmoprt': 'Company',
      'commdt': 'Commodity',
      'tipopr': 'Stage',
      'skblok': 'Decree no.',
      'lublok': 'Area (ha)',
      'datstr': 'Valid from',
      'datend': 'Valid until',
      'status': 'Status',
      'kab': 'Regency',
    },
    attribution: 'Mining permits: ESDM / BIG Satu Peta',
    theme: 'Mining Permits',
  ),
  GovLayer(
    def: const DatasetDef(
      id: 'plantation-permits',
      name: 'Oil palm permits (location and business permits)',
      category: DataCategory.permits,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'Oil palm location permits (izin lokasi) and plantation business permits (IUP-B) published in Satu '
          'Peta, with company, group, decree and area. Tap an area to read its record.',
      provider: 'Regency governments via BIG Satu Peta (Peta Perizinan Usaha Bidang Perkebunan)',
      license: _satuPetaLicence,
      coverage: 'Only some regencies (e.g. Kutai Barat, Kutai Kartanegara, Kutai Timur, Paser, parts of Riau, Papua and '
          'West Sulawesi)',
      resolution: 'Permit boundaries',
      period: 'Edition in Satu Peta',
      updateFrequency: 'Irregular',
      limitations: [
        'Covers only the regencies that published data — most of Indonesia has no data here. No colour means '
            '"no data", not "no permit".',
        'Not HGU (land title); HGU is published by ATR/BPN.',
      ],
      sourceUrl: 'https://tanahair.indonesia.go.id',
    ),
    service: GovService.arcgis,
    url: '$kSatuPeta/PERIZINAN_DAN_PERTANAHAN/MapServer',
    layers: '26',
    // 29 regency layers: one request would be about 30,000 characters, so they go in parts of at
    // most 7 (each part ~7,000 characters), grouped by region.
    dynamic: (labels) => [
      for (final ids in const [
        [36, 37, 38, 39], // East Kalimantan
        [40, 41, 42, 43, 44, 45, 46], // Riau
        [47, 48, 49], // Riau (Siak), West Sulawesi
        [28, 29, 30, 31, 32, 33, 34], // Papua, location permits
        [35, 51, 52, 53, 54, 55, 56], // Papua
        [57],
      ])
        _arcDynamic([
          ([for (final i in ids) if (i < 50) i], _fill(0xFF734C00, 0xFF4E3400)),
          ([for (final i in ids) if (i > 50) i], _fill(0xFFFFAA00, 0xFFB37400)),
        ], labels: labels, labelField: 'nama_prsh', labelFieldOf: _palmNameField, labelColor: 0xFF4E2A00),
    ],
    labelField: 'nama_prsh',
    legend: const [
      ('Location permit (izin lokasi)', 0xFF734C00),
      ('Business permit (IUP-B)', 0xFFFFAA00),
    ],
    fields: const {
      'nama_prsh': 'Company',
      'nama_perus': 'Company',
      'name_obj': 'Company',
      'grp_usaha': 'Business group',
      'group_usah': 'Business group',
      'name_grp': 'Business group',
      'sk_ilok': 'Location permit no.',
      'sk': 'Decree no.',
      'luassk_ilo': 'Area in permit (ha)',
      'luas_sk': 'Area in permit (ha)',
      'nmr_sk_il': 'Location permit no.',
      'tgl_sk_il': 'Location permit date',
      'luas_sk_il': 'Area in permit (ha)',
      'nmr_sk_iup': 'Business permit no.',
      'tgl_sk_iup': 'Business permit date',
      'luas_sk_iu': 'Area in permit (ha)',
      'status': 'Status',
      'kabupaten': 'Regency',
      'kab': 'Regency',
    },
    attribution: 'Plantation permits: BIG Satu Peta',
    theme: 'Oil Palm Permits',
  ),
  GovLayer(
    def: const DatasetDef(
      id: 'hgu-palm',
      name: 'HGU and oil palm cover (all Indonesia)',
      category: DataCategory.permits,
      kind: DataKind.reference,
      type: DataType.polygons,
      description: 'Plantation land titles (HGU) and oil palm cover for all of Indonesia, from the government\'s '
          'indicative overlap map PITTI (Kepmenko Ekon No. 134 Tahun 2022): HGU with oil palm, HGU with other crops, and '
          'oil palm outside any HGU, inside or outside the forest area. Tap an area to read its category, scheme and '
          'regency.',
      provider: 'Kemenko Perekonomian / BIG via Satu Peta (PITTI HGU dan Tutupan Kelapa Sawit)',
      license: _satuPetaLicence,
      coverage: 'Indonesia',
      resolution: 'Indicative map',
      period: 'PITTI, Kepmenko Ekon No. 134 Tahun 2022',
      updateFrequency: 'Irregular',
      limitations: [
        'Indicative: drawn to find overlaps between maps, not a legal boundary of a title or permit.',
        'No company names: the HGU holders are not published in this map.',
        'Oil palm cover is mapped from imagery of its time; newer planting or clearing is not shown.',
        'Drawn from zoom level 7.',
      ],
      sourceUrl: 'https://tanahair.indonesia.go.id',
    ),
    service: GovService.arcgis,
    url: '$kSatuPeta/PERENCANAAN_RUANG/MapServer',
    layers: '98',
    dynamic: (_) => [_pittiDynamic],
    legend: const [
      ('HGU with oil palm cover', 0xFFE67800),
      ('HGU with other cover', 0xFFA05AC8),
      ('Oil palm cover outside HGU', 0xFFFFCD3C),
    ],
    fields: const {
      'ktgr_ktdsn': 'Category',
      'skema': 'Scheme',
      'tipologi': 'Typology',
      'luas_pitti': 'Area (ha)',
      'wadmkk': 'Regency',
      'wadmpr': 'Province',
      'dsr_hukum': 'Legal basis',
    },
    attribution: 'HGU and oil palm cover: PITTI, BIG Satu Peta',
    theme: 'HGU and Oil Palm Cover',
    minZoom: 7,
  ),
];

/// PITTI HGU / oil palm, coloured by category (the service's own style colours only one class).
final _pittiDynamic = () {
  Map<String, Object?> fill(int argb, int outline) => {
        'type': 'esriSFS',
        'style': 'esriSFSSolid',
        'color': _rgba(argb, 130),
        'outline': {'type': 'esriSLS', 'style': 'esriSLSSolid', 'color': _rgba(outline), 'width': 0.5},
      };
  final hguPalm = fill(0xFFE67800, 0xFF964600), hguOther = fill(0xFFA05AC8, 0xFF64328C), palm = fill(0xFFFFCD3C, 0xFFAA8200);
  final infos = [
    for (final w in ['di luar', 'dalam']) ...[
      {'value': 'HGU dengan Tutupan Kelapa Sawit $w Kawasan Hutan', 'symbol': hguPalm},
      {'value': 'HGU dengan Tutupan Non Kelapa Sawit $w Kawasan Hutan', 'symbol': hguOther},
      {'value': 'Tutupan Kelapa Sawit Non HGU $w Kawasan Hutan', 'symbol': palm},
    ],
  ];
  return jsonEncode([
    {
      'id': 98,
      'source': {'type': 'mapLayer', 'mapLayerId': 98},
      'drawingInfo': {
        'renderer': {'type': 'uniqueValue', 'field1': 'ktgr_ktdsn', 'uniqueValueInfos': infos},
      },
    },
  ]);
}();

/// Layers kept in the code but not offered for now (owner's decision, 2026-12-04): oil palm permits
/// cover only some regencies, and HGU / oil palm cover is to be discussed first.
const kPausedGovLayers = {'plantation-permits', 'hgu-palm'};

/// The government layers offered in the app.
final govLayers = [for (final l in allGovLayers) if (!kPausedGovLayers.contains(l.id)) l];

GovLayer? govLayer(String id) => govLayers.where((l) => l.id == id).firstOrNull;
