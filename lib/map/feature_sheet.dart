import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import '../wmp/gpkg_geometry.dart' show GpkgGeometry;
import '../wmp/gpkg_reader.dart';
import '../wmp/wmp_manifest.dart';
import '../app/i18n.dart';
import '../geo/geodesy.dart';
import '../geo/spatial.dart';
import '../userdata/annotation.dart';

const _verification = {
  'unverified': 'Unverified',
  'verified_by_user': 'Checked by the project author',
  'disputed': 'Disputed',
  'superseded': 'Superseded',
};

/// Bottom sheet with the attributes of tapped features (spec §6.2 popup rules) and their documents.
Future<void> showFeatureSheet(
  BuildContext context, {
  required String projectDir,
  required WmpManifest manifest,
  required List<({String layerUid, int fid})> picks,
  Widget? header, // e.g. the data-layer readings at the tapped point
  List<Annotation> markers = const [], // the user's points, to list those inside a tapped polygon
}) async {
  final gpkg = GpkgReader(p.join(projectDir, 'data', 'vectors.gpkg'));
  final records = <(WmpLayer, FeatureRecord)>[];
  try {
    for (final pick in picks) {
      final layer = manifest.layer(pick.layerUid);
      final rec = layer == null ? null : gpkg.byWmpFid(layer, pick.fid);
      if (layer != null && rec != null) records.add((layer, rec));
    }
  } finally {
    gpkg.close();
  }
  if (records.isEmpty) return;
  // checked off the UI thread: one real polygon of 600 000 vertices takes about a second
  final (problems, overlaps) = await compute(_analyse, [for (final (_, r) in records) r.geometry]);
  List<(String, double)> overlapsOf(int i) => [
        for (var j = 0; j < records.length; j++)
          if (overlaps[i][j] case final m2?) (_title(records[j].$1, records[j].$2), m2),
      ];
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, controller) => records.length == 1
          ? _FeatureView(records.first.$1, records.first.$2, manifest, projectDir, controller, header, markers, problems.first, overlapsOf(0))
          : DefaultTabController(
              length: records.length,
              child: Column(children: [
                TabBar(isScrollable: true, tabs: [for (final (l, r) in records) Tab(text: _title(l, r))]),
                Expanded(
                  child: TabBarView(children: [
                    for (var i = 0; i < records.length; i++)
                      _FeatureView(records[i].$1, records[i].$2, manifest, projectDir, null, header, markers, problems[i], overlapsOf(i)),
                  ]),
                ),
              ]),
            ),
    ),
  );
}

/// Geometry problems of each feature, and the m² each polygon shares with each other one (polygons hit
/// by the same tap overlap there). Top level, so `compute` sends only the geometries.
(List<Set<String>>, List<List<double?>>) _analyse(List<GpkgGeometry> gs) => (
      [for (final g in gs) geometryProblems(g.type, g.coordinates)],
      [
        for (var i = 0; i < gs.length; i++)
          [
            for (var j = 0; j < gs.length; j++)
              i == j || gs[i].srsId != 4326 || gs[j].srsId != 4326
                  ? null
                  : overlapArea(gs[i].type, gs[i].coordinates, gs[j].type, gs[j].coordinates),
          ],
      ],
    );

String _fmt(Object? v) => v == null || (v is String && v.trim().isEmpty) ? '—' : '$v';

/// Share of [whole] as "12.3 % of this".
String _percent(double part, double whole) =>
    '${whole > 0 ? (100 * part / whole).toStringAsFixed(1) : '0'} % ${tr('of this')}';

String _title(WmpLayer l, FeatureRecord r) {
  final f = l.fieldWithRole('title');
  return f == null ? l.name : _fmt(r.attributes[f.name]);
}

class _FeatureView extends StatelessWidget {
  const _FeatureView(this.layer, this.record, this.manifest, this.projectDir, this.controller, this.header, this.markers, this.problems, this.overlaps);
  final Set<String> problems;
  final List<(String, double)> overlaps; // other tapped polygon's title, m² shared with this one
  final Widget? header;
  final List<Annotation> markers;
  final WmpLayer layer;
  final FeatureRecord record;
  final WmpManifest manifest;
  final String projectDir;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final titleField = layer.fieldWithRole('title');
    final subtitleField = layer.fieldWithRole('subtitle');
    final key = '${record.attributes[layer.featureKey] ?? (layer.featureKey == 'wmp_fid' ? record.wmpFid : '')}';
    final docs = [...manifest.documentsForFeature(layer.uid, key), ...manifest.documentsForLayer(layer.uid)];
    final fields = layer.popupFields.where((f) => f != titleField && f != subtitleField).toList();
    // geometries are WGS 84 after Builder's export; another CRS would give a wrong number, so none is shown
    final g = record.geometry;
    final measure = g.srsId == 4326 ? polygonMeasure(g.type, g.coordinates) : null;
    final inside = measure == null
        ? const <String>[]
        : [for (final m in markers) if (pointInPolygon(m.point, g.type, g.coordinates)) m.displayName];
    return ListView(controller: controller, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
      if (header != null) ...[const SizedBox(height: 8), header!],
      Text(_title(layer, record), style: t.titleLarge),
      if (subtitleField != null) Text(_fmt(record.attributes[subtitleField.name]), style: t.bodyMedium),
      Text(layer.name, style: t.labelMedium?.copyWith(color: Theme.of(context).colorScheme.outline)),
      if (measure != null) ...[
        const SizedBox(height: 8),
        SelectableText('${tr('Area')} ${formatArea(measure.area)}\n${tr('Perimeter')} ${formatDistance(measure.perimeter)}'
            '\n${tr('Markers inside')} ${summarizeInside(inside)}'
            '${[for (final (name, m2) in overlaps) '\n${tr('Overlap with')} $name: ${formatArea(m2)} (${_percent(m2, measure.area)})'].join()}',
            style: t.bodyMedium),
      ],
      if (problems.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 6),
            Expanded(
              child: Text('${tr('Geometry has errors: area may be wrong')} (${problems.map(tr).join(', ')})',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
            ),
          ]),
        ),
      const Divider(height: 24),
      for (final f in fields)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: Text(f.label, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline))),
            Expanded(flex: 3, child: SelectableText(_fmt(record.attributes[f.name]), style: t.bodyMedium)),
          ]),
        ),
      if (docs.isNotEmpty) ...[
        const Divider(height: 24),
        Text(tr('Documents'), style: t.titleSmall),
        for (final d in docs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(d.title),
            subtitle: Text([
              if (d.documentNumber != null) d.documentNumber!,
              if (d.issuedDate != null) d.issuedDate!,
              '${_verification[d.verificationStatus] ?? d.verificationStatus} (author\'s claim)',
            ].join(' · ')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _open(context, d),
          ),
      ],
    ]);
  }

  Future<void> _open(BuildContext context, WmpDocument d) async {
    final path = p.joinAll([projectDir, ...d.assetPath.split('/')]);
    if (!File(path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Document file is missing.'))));
      return;
    }
    final r = await OpenFilex.open(path, type: d.mediaType);
    if (r.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cannot open document: ${r.message}')));
    }
  }
}
