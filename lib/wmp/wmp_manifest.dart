/// Typed model of `manifest.json` (WMP 0.1) + structural validation.
///
/// Mirrors the Builder's reference validator (`formats/wmp_manifest.py`). Parsing is tolerant:
/// unknown keys are ignored (forward compatibility, spec §2) and problems become [WmpIssue]s.
library;

import 'wmp_issue.dart';
import 'wmp_version.dart';

final _uidRe = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

class BBox {
  const BBox(this.west, this.south, this.east, this.north);

  final double west, south, east, north;

  static BBox? fromJson(Object? json) {
    if (json is! Map) return null;
    final v = [json['west'], json['south'], json['east'], json['north']];
    if (v.any((e) => e is! num)) return null;
    return BBox((v[0] as num).toDouble(), (v[1] as num).toDouble(), (v[2] as num).toDouble(), (v[3] as num).toDouble());
  }

  bool get isValid =>
      west >= -180 && east <= 180 && south >= -90 && north <= 90 && west <= east && south <= north;
}

class WmpField {
  const WmpField({required this.name, required this.type, this.alias, this.visible = true, this.order = 0, this.role});

  final String name;
  final String type; // string | integer | real | boolean | date | datetime | time | binary | json
  final String? alias;
  final bool visible;
  final int order;
  final String? role; // title | subtitle | image | link

  String get label => (alias != null && alias!.isNotEmpty) ? alias! : name;
}

class WmpLayer {
  WmpLayer({
    required this.uid,
    required this.name,
    required this.kind,
    required this.visible,
    this.description = '',
    this.geometryType,
    this.assetPath,
    this.table,
    this.tilesetUid,
    this.featureCount,
    this.fields = const [],
    this.featureKey = 'wmp_fid',
    this.styleId,
    this.labelId,
    this.extent,
    this.minZoom,
    this.maxZoom,
    this.attribution = '',
    this.sourceCrs = '',
    this.documentUids = const [],
  });

  final String uid, name, kind, description;
  final bool visible;
  final String? geometryType, assetPath, table, tilesetUid, styleId, labelId;
  final int? featureCount;
  final List<WmpField> fields;
  final String featureKey;
  final BBox? extent;
  final double? minZoom, maxZoom;
  final String attribution, sourceCrs;
  final List<String> documentUids;

  bool get isVector => kind == 'vector';
  bool get isTable => kind == 'table';
  bool get isRasterTiles => kind == 'raster_tiles';
  bool get isKnownKind => const {'vector', 'table', 'raster_tiles', 'vector_tiles'}.contains(kind);

  /// Visible fields in popup order (spec §6.2).
  List<WmpField> get popupFields => [...fields.where((f) => f.visible)]..sort((a, b) => a.order.compareTo(b.order));

  WmpField? fieldWithRole(String role) => fields.where((f) => f.role == role).firstOrNull;
}

sealed class WmpTreeNode {}

class WmpTreeLayer extends WmpTreeNode {
  WmpTreeLayer(this.layerUid);
  final String layerUid;
}

class WmpTreeGroup extends WmpTreeNode {
  WmpTreeGroup(this.name, this.children, {this.expanded = true, this.visible = true});
  final String name;
  final List<WmpTreeNode> children;
  final bool expanded, visible;
}

class WmpDocumentLink {
  const WmpDocumentLink(this.target, {this.layerUid, this.key});
  final String target; // project | layer | feature
  final String? layerUid, key;
}

class WmpDocument {
  const WmpDocument({
    required this.uid,
    required this.assetPath,
    required this.title,
    required this.mediaType,
    required this.verificationStatus,
    this.fileName = '',
    this.category = 'other',
    this.documentNumber,
    this.issuingAuthority,
    this.issuedDate,
    this.source,
    this.verificationNote,
    this.links = const [],
  });

  final String uid, assetPath, title, mediaType, verificationStatus, fileName, category;
  final String? documentNumber, issuingAuthority, issuedDate, source, verificationNote;
  final List<WmpDocumentLink> links;
}

class WmpTileset {
  const WmpTileset({
    required this.uid,
    required this.assetPath,
    required this.format,
    required this.tileType,
    required this.tileFormat,
    required this.minZoom,
    required this.maxZoom,
    required this.bounds,
    this.sparse = false,
    this.attribution = '',
  });

  final String uid, assetPath, format, tileType, tileFormat, attribution;
  final int minZoom, maxZoom;
  final BBox bounds;
  final bool sparse;
}

class WmpAsset {
  const WmpAsset(this.path, this.size, this.sha256, this.mediaType);
  final String path, sha256, mediaType;
  final int size;
}

class WmpLegendEntry {
  const WmpLegendEntry({required this.layerUid, required this.label, this.description = '', this.visible = true,
      this.group = '', this.symbolId, this.items = const []});
  final String layerUid, label, description, group;
  final bool visible;
  final String? symbolId;
  final List<({String label, String symbolId})> items;
}

class WmpManifest {
  WmpManifest._(this.raw);

  final Map<String, dynamic> raw;
  late final String formatVersion;
  late final String projectUid, projectName, projectDescription, projectAuthor;
  late final String createdAt, modifiedAt;
  late final String? thumbnailPath;
  late final BBox? defaultExtent;
  late final String sourceProjectCrs;
  late final String generator;
  late final List<WmpLayer> layers; // drawing order: bottom → top
  late final List<WmpTreeNode> layerTree; // display order: top → bottom
  late final String legendTitle;
  late final List<WmpLegendEntry> legend;
  late final List<WmpDocument> documents;
  late final List<WmpTileset> tilesets;
  late final List<WmpAsset> assets;

  WmpLayer? layer(String uid) => layers.where((l) => l.uid == uid).firstOrNull;
  WmpTileset? tileset(String uid) => tilesets.where((t) => t.uid == uid).firstOrNull;

  List<WmpDocument> documentsForFeature(String layerUid, String key) => documents
      .where((d) => d.links.any((l) => l.target == 'feature' && l.layerUid == layerUid && l.key == key))
      .toList();

  List<WmpDocument> documentsForLayer(String layerUid) =>
      documents.where((d) => d.links.any((l) => l.target == 'layer' && l.layerUid == layerUid)).toList();

  List<WmpDocument> get projectDocuments =>
      documents.where((d) => d.links.any((l) => l.target == 'project')).toList();

  /// Parse + validate. Returns the manifest (possibly partial) and issues.
  static (WmpManifest, List<WmpIssue>) parse(Map<String, dynamic> json, {Set<String> archiveEntries = const {}}) {
    final issues = <WmpIssue>[];
    void err(String code, String msg) => issues.add(WmpIssue(WmpSeverity.error, code, msg));
    void warn(String code, String msg) => issues.add(WmpIssue(WmpSeverity.warning, code, msg));
    String str(Map m, String k, [String d = '']) => m[k] is String ? m[k] as String : d;
    Map map(Object? o) => o is Map ? o : const {};
    List list(Object? o) => o is List ? o : const [];

    final m = WmpManifest._(json);
    if (json['format'] != kWmpFormat) err('manifest.format', "'format' must be '$kWmpFormat'");
    m.formatVersion = str(json, 'format_version');
    switch (checkCompatible(m.formatVersion)) {
      case VersionCompat.unsupported:
        err('manifest.version', 'Package format ${m.formatVersion} is not supported by this Viewer ($kWmpFormatVersion).');
      case VersionCompat.newerMinor:
        warn('manifest.newer_minor', 'Package uses a newer format (${m.formatVersion}); some features may be ignored.');
      case VersionCompat.same:
        break;
    }
    final gen = map(json['generator']);
    m.generator = '${str(gen, 'name', '?')} ${str(gen, 'version')}'.trim();

    final p = map(json['project']);
    m.projectUid = str(p, 'uid');
    if (!_uidRe.hasMatch(m.projectUid)) err('manifest.uid', 'project.uid is not a lower-case UUID');
    m.projectName = str(p, 'name');
    if (m.projectName.trim().isEmpty) err('manifest.missing', 'project.name is missing');
    m.projectDescription = str(p, 'description');
    m.projectAuthor = str(p, 'author');
    m.createdAt = str(p, 'created_at');
    m.modifiedAt = str(p, 'modified_at');
    m.thumbnailPath = p['thumbnail'] is String ? p['thumbnail'] as String : null;
    m.defaultExtent = BBox.fromJson(p['default_extent']);
    if (m.defaultExtent == null || !m.defaultExtent!.isValid) err('manifest.bbox', 'project.default_extent is invalid');

    final crs = map(json['crs']);
    if (crs['storage'] != kWmpStorageCrs) err('manifest.crs', 'crs.storage must be $kWmpStorageCrs');
    m.sourceProjectCrs = str(crs, 'source_project');

    m.assets = [
      for (final a in list(json['assets']))
        if (a is Map && a['path'] is String)
          WmpAsset(a['path'] as String, (a['size'] as num?)?.toInt() ?? -1, str(a, 'sha256'), str(a, 'media_type'))
    ];
    final listed = {for (final a in m.assets) a.path};
    for (final a in m.assets) {
      if (!isSafeEntryPath(a.path)) err('manifest.unsafe_path', 'Unsafe asset path: ${a.path}');
    }
    if (archiveEntries.isNotEmpty) {
      for (final pth in listed.difference(archiveEntries)) {
        err('package.asset_missing', 'Listed asset missing from archive: $pth');
      }
      for (final pth in archiveEntries.difference({...listed, 'mimetype', 'manifest.json'})) {
        warn('package.asset_unlisted', 'Archive entry not listed in assets: $pth');
      }
    }
    void ref(Object? path, String where) {
      if (!isSafeEntryPath(path)) {
        err('manifest.unsafe_path', '$where: unsafe or missing path');
      } else if (!listed.contains(path)) {
        err('manifest.dangling', '$where references unlisted asset $path');
      }
    }

    if (m.thumbnailPath != null) ref(m.thumbnailPath, 'project.thumbnail');

    m.layers = [];
    for (final (i, l) in list(json['layers']).indexed) {
      if (l is! Map || l['uid'] is! String) {
        err('manifest.missing', 'layers[$i]: missing uid');
        continue;
      }
      final src = map(l['source']);
      final layer = WmpLayer(
        uid: l['uid'] as String,
        name: str(l, 'name', '(unnamed)'),
        description: str(l, 'description'),
        kind: str(l, 'kind', 'unknown'),
        visible: l['visible'] != false,
        geometryType: l['geometry_type'] as String?,
        assetPath: src['asset'] as String?,
        table: src['table'] as String?,
        tilesetUid: src['tileset'] as String?,
        featureCount: (l['feature_count'] as num?)?.toInt(),
        fields: [
          for (final (j, f) in list(map(l['schema'])['fields']).indexed)
            if (f is Map && f['name'] is String)
              WmpField(
                name: f['name'] as String,
                type: str(f, 'type', 'string'),
                alias: f['alias'] as String?,
                visible: f['visible'] != false,
                order: (f['order'] as num?)?.toInt() ?? j,
                role: f['role'] as String?,
              )
        ],
        featureKey: str(l, 'feature_key', 'wmp_fid'),
        styleId: l['style'] as String?,
        labelId: l['label'] as String?,
        extent: BBox.fromJson(l['extent']),
        minZoom: (l['min_zoom'] as num?)?.toDouble(),
        maxZoom: (l['max_zoom'] as num?)?.toDouble(),
        attribution: str(l, 'attribution'),
        sourceCrs: str(l, 'source_crs'),
        documentUids: [for (final d in list(l['documents'])) if (d is String) d],
      );
      if (!_uidRe.hasMatch(layer.uid)) err('manifest.uid', 'layers[$i].uid is not a lower-case UUID');
      if (!layer.isKnownKind) {
        warn('manifest.unknown_kind', "Layer '${layer.name}' has unknown kind '${layer.kind}' and will be skipped.");
      } else if (layer.isVector || layer.isTable) {
        ref(layer.assetPath, 'layers[$i].source.asset');
        if (layer.table != tableNameFor(layer.uid)) err('manifest.table', "Layer '${layer.name}': unexpected table name");
        if (layer.isVector && !const {'point', 'line', 'polygon'}.contains(layer.geometryType)) {
          err('manifest.geometry', "Layer '${layer.name}': geometry_type must be point, line or polygon");
        }
      }
      m.layers.add(layer);
    }
    final uids = m.layers.map((l) => l.uid).toList();
    if (uids.toSet().length != uids.length) err('manifest.duplicate', 'Duplicate layer uids');

    final seen = <String>[];
    List<WmpTreeNode> walk(Object? nodes) => [
          for (final n in list(nodes))
            if (n is Map && n['type'] == 'layer' && n['layer'] is String)
              (() {
                seen.add(n['layer'] as String);
                return WmpTreeLayer(n['layer'] as String);
              })()
            else if (n is Map && n['type'] == 'group')
              WmpTreeGroup(str(n, 'name'), walk(n['children']),
                  expanded: n['expanded'] != false, visible: n['visible'] != false)
        ];
    m.layerTree = walk(json['layer_tree']);
    for (final uid in uids) {
      final count = seen.where((s) => s == uid).length;
      if (count != 1) err('manifest.tree', 'Layer $uid must appear exactly once in layer_tree (found $count)');
    }

    final legend = map(json['legend']);
    m.legendTitle = str(legend, 'title');
    m.legend = [
      for (final e in list(legend['entries']))
        if (e is Map && e['layer'] is String)
          WmpLegendEntry(
            layerUid: e['layer'] as String,
            label: str(e, 'label'),
            description: str(e, 'description'),
            visible: e['visible'] != false,
            group: str(e, 'group'),
            symbolId: e['symbol'] as String?,
            items: [
              for (final it in list(e['items']))
                if (it is Map) (label: str(it, 'label'), symbolId: str(it, 'symbol'))
            ],
          )
    ];

    m.documents = [];
    for (final (i, d) in list(json['documents']).indexed) {
      if (d is! Map) continue;
      ref(d['asset'], 'documents[$i].asset');
      final links = <WmpDocumentLink>[];
      for (final lk in list(d['links'])) {
        if (lk is! Map) continue;
        final target = str(lk, 'target');
        final layerUid = lk['layer'] as String?;
        if (target != 'project' && !uids.contains(layerUid)) {
          err('manifest.dangling', 'documents[$i]: link to a layer not in the package');
          continue;
        }
        links.add(WmpDocumentLink(target, layerUid: layerUid, key: lk['key']?.toString()));
      }
      m.documents.add(WmpDocument(
        uid: str(d, 'uid'),
        assetPath: str(d, 'asset'),
        title: str(d, 'title', '(untitled)'),
        mediaType: str(d, 'media_type', 'application/octet-stream'),
        verificationStatus: str(d, 'verification_status', 'unverified'),
        fileName: str(d, 'file_name'),
        category: str(d, 'category', 'other'),
        documentNumber: d['document_number'] as String?,
        issuingAuthority: d['issuing_authority'] as String?,
        issuedDate: d['issued_date'] as String?,
        source: d['source'] as String?,
        verificationNote: d['verification_note'] as String?,
        links: links,
      ));
    }

    m.tilesets = [];
    for (final (i, t) in list(json['tilesets']).indexed) {
      if (t is! Map) continue;
      ref(t['asset'], 'tilesets[$i].asset');
      final bounds = BBox.fromJson(t['bounds']);
      if (bounds == null) {
        err('manifest.tileset', 'tilesets[$i]: invalid bounds');
        continue;
      }
      m.tilesets.add(WmpTileset(
        uid: str(t, 'uid'),
        assetPath: str(t, 'asset'),
        format: str(t, 'format'),
        tileType: str(t, 'tile_type'),
        tileFormat: str(t, 'tile_format', 'png'),
        minZoom: (t['min_zoom'] as num?)?.toInt() ?? 0,
        maxZoom: (t['max_zoom'] as num?)?.toInt() ?? 0,
        bounds: bounds,
        sparse: t['sparse'] == true,
        attribution: str(t, 'attribution'),
      ));
    }
    for (final l in m.layers.where((l) => l.isRasterTiles)) {
      if (m.tileset(l.tilesetUid ?? '') == null) {
        err('manifest.dangling', "Layer '${l.name}' references an unknown tileset");
      }
    }
    return (m, issues);
  }
}
