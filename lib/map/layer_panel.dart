import 'package:flutter/material.dart';

import '../overlays/overlay_item.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import '../app/i18n.dart';

/// Layer tree (top → bottom, groups as in the Builder), visibility toggles and legend swatches.
Future<void> showLayerPanel(
  BuildContext context, {
  required WmpManifest? manifest,
  required Map<String, dynamic> styles,
  required bool Function(String layerUid) visibleOf,
  required void Function(String layerUid, bool visible) onToggle,
  List<OverlayItem> overlays = const [],
  bool Function(String id)? overlayVisible,
  void Function(String id, bool visible)? onOverlayToggle,
  List<UserLayerEntry> userLayers = const [],
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (_, controller) => StatefulBuilder(
        builder: (context, setState) {
          final symbols = (styles['symbols'] as Map?)?.cast<String, dynamic>() ?? const {};
          Widget layerTile(WmpLayer l, int depth) {
            final entry = manifest!.legend.where((e) => e.layerUid == l.uid).firstOrNull;
            final items = entry?.items ?? const [];
            final swatch = entry?.symbolId != null ? symbols[entry!.symbolId] as Map? : null;
            return Padding(
              padding: EdgeInsets.only(left: 16.0 * depth),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  dense: true,
                  value: visibleOf(l.uid),
                  onChanged: (v) {
                    onToggle(l.uid, v);
                    setState(() {});
                  },
                  secondary: swatch != null
                      ? LegendSwatch(swatch.cast<String, dynamic>(), geometry: l.geometryType)
                      : Icon(_kindIcon(l), size: 20),
                  title: Text(entry?.label.isNotEmpty == true ? entry!.label : l.name),
                  subtitle: Text([
                    if (l.isRasterTiles) 'offline tiles' else (l.geometryType ?? l.kind),
                    if (l.featureCount != null) '${l.featureCount} features',
                    if (l.description.isNotEmpty) l.description,
                  ].join(' · ')),
                ),
                for (final it in items)
                  Padding(
                    padding: const EdgeInsets.only(left: 72, bottom: 4),
                    child: Row(children: [
                      LegendSwatch(((symbols[it.symbolId] as Map?) ?? const {}).cast<String, dynamic>(), geometry: l.geometryType, size: 16),
                      const SizedBox(width: 8),
                      Expanded(child: Text(it.label.isEmpty ? '(other)' : it.label, style: Theme.of(context).textTheme.bodySmall)),
                    ]),
                  ),
              ]),
            );
          }

          List<Widget> walk(List<WmpTreeNode> nodes, int depth) => [
                for (final n in nodes)
                  switch (n) {
                    WmpTreeGroup g => ExpansionTile(
                        initiallyExpanded: g.expanded,
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(g.name),
                        childrenPadding: EdgeInsets.zero,
                        children: walk(g.children, depth + 1),
                      ),
                    WmpTreeLayer t => manifest!.layer(t.layerUid) == null
                        ? const SizedBox.shrink()
                        : layerTile(manifest.layer(t.layerUid)!, depth),
                  }
              ];
          final m = manifest;
          return ListView(controller: controller, children: [
            if (m != null) ...[
              ListTile(
                title: Text(m.legendTitle.isNotEmpty ? m.legendTitle : m.projectName,
                    style: Theme.of(context).textTheme.titleLarge),
                subtitle: Text('${m.layers.length} layers · top of the list is drawn on top'),
              ),
              ...walk(m.layerTree, 0),
            ],
            if (overlays.isNotEmpty) ...[
              ListTile(title: Text(tr('My data'), style: Theme.of(context).textTheme.titleMedium),
                  subtitle: Text(tr('Files opened on this device'))),
              for (final o in overlays)
                SwitchListTile(
                  dense: true,
                  value: overlayVisible?.call(o.id) ?? true,
                  onChanged: (v) {
                    onOverlayToggle?.call(o.id, v);
                    setState(() {});
                  },
                  secondary: o.kind == OverlayKind.geopdf
                      ? const Icon(Icons.picture_as_pdf_outlined, size: 20)
                      : Icon(Icons.circle, size: 16, color: Color(parseWmpColor(o.color) ?? 0xFFE53935)),
                  title: Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(o.kind == OverlayKind.geopdf ? 'PDF map' : '${o.featureCount} features · ${o.sourceFile}'),
                ),
            ],
            if (userLayers.isNotEmpty) ...[
              ListTile(title: Text(tr('Created in WanoMaps'), style: Theme.of(context).textTheme.titleMedium),
                  subtitle: Text(tr('Markers, drawings and GPS tracks'))),
              for (final u in userLayers)
                SwitchListTile(
                  dense: true,
                  value: u.visible(),
                  onChanged: (v) {
                    u.onToggle(v);
                    setState(() {});
                  },
                  secondary: Icon(u.icon, size: 20),
                  title: Text(u.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(u.subtitle),
                ),
            ],
            if (m == null && overlays.isEmpty && userLayers.isEmpty)
              ListTile(title: Text(tr('Nothing on the map yet')), subtitle: Text(tr('Open a project or file in Library.'))),
            const SizedBox(height: 24),
          ]);
        },
      ),
    ),
  );
}

/// A switchable entry for data created in the Viewer (markers, tracks).
class UserLayerEntry {
  const UserLayerEntry({required this.icon, required this.title, required this.subtitle, required this.visible, required this.onToggle});
  final IconData icon;
  final String title, subtitle;
  final bool Function() visible;
  final void Function(bool) onToggle;
}

IconData _kindIcon(WmpLayer l) => switch (l.geometryType ?? l.kind) {
      'point' => Icons.place_outlined,
      'line' => Icons.timeline,
      'polygon' => Icons.pentagon_outlined,
      'raster_tiles' => Icons.grid_on,
      'table' => Icons.table_chart_outlined,
      _ => Icons.layers_outlined,
    };

/// Small preview of a WMP symbol (fill / line / marker).
class LegendSwatch extends StatelessWidget {
  const LegendSwatch(this.symbol, {super.key, this.geometry, this.size = 22});
  final Map<String, dynamic> symbol;
  final String? geometry;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _SwatchPainter(symbol)));
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.s);
  final Map<String, dynamic> s;

  @override
  void paint(Canvas canvas, Size size) {
    Color c(Object? v, int fallback) => Color(parseWmpColor(v) ?? fallback);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = c(s['stroke'], 0xFF000000)
      ..strokeWidth = ((s['stroke_width'] as num?)?.toDouble() ?? 1).clamp(0.5, 3.0);
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    switch (s['type']) {
      case 'line':
        canvas.drawLine(r.centerLeft, r.centerRight, stroke..strokeWidth = ((s['stroke_width'] as num?)?.toDouble() ?? 2).clamp(1.0, 5.0));
      case 'marker':
        canvas.drawCircle(r.center, r.width / 3, Paint()..color = c(s['fill'], 0xFF3B82F6));
        if (((s['stroke_width'] as num?) ?? 0) > 0) canvas.drawCircle(r.center, r.width / 3, stroke);
      default:
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), Paint()..color = c(s['fill'], 0x553B82F6));
        if (((s['stroke_width'] as num?) ?? 0) > 0) canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _SwatchPainter old) => old.s != s;
}
