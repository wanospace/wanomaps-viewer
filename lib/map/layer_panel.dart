import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../overlays/overlay_item.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import '../app/i18n.dart';
import '../app/theme.dart';
import '../app/ui.dart';

/// Layer tree (top → bottom, groups as in the Builder), visibility toggles, legend swatches and an
/// opacity slider per layer. Imported files ([overlays], bottom first) can be moved up and down; the
/// new order is handed to [onOverlayOrder] when the panel closes, because applying it rebuilds the map.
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
  double Function(String key)? opacityOf,
  void Function(String key, double opacity)? onOpacity,
  void Function(List<OverlayItem> bottomFirst)? onOverlayOrder,
  List<RefLayerEntry> reference = const [], // OpenStreetMap roads and rivers
  void Function(Set<String> below)? onReferenceOrder, // applied when the panel closes (rebuilds the map)
  List<DataLayerEntry> data = const [], // Map intelligence overlays switched on (rainfall, land cover…)
}) async {
  final below = {for (final r in reference) if (r.below) r.id};
  final shown = overlays.reversed.toList(); // top of the list is drawn on top
  final tuning = <String>{}; // layers whose opacity row is open
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (_, controller) => StatefulBuilder(
        builder: (context, setState) {
          final symbols = (styles['symbols'] as Map?)?.cast<String, dynamic>() ?? const {};
          // the visibility switch, with an opacity button when the map can fade this layer
          Widget switches(String key, bool value, void Function(bool) onChanged) => Row(mainAxisSize: MainAxisSize.min, children: [
                if (onOpacity != null)
                  IconButton(
                    icon: Icon(tuning.contains(key) ? Icons.opacity : Icons.opacity_outlined, size: 20),
                    tooltip: tr('Opacity'),
                    onPressed: () => setState(() => tuning.contains(key) ? tuning.remove(key) : tuning.add(key)),
                  ),
                Switch(value: value, onChanged: (v) => setState(() => onChanged(v))),
              ]);
          Widget fader(String key, {List<Widget> extra = const [], void Function(double)? onSet}) {
            if (!tuning.contains(key) || onOpacity == null) return const SizedBox.shrink();
            final v = opacityOf?.call(key) ?? 1;
            return Padding(
              padding: const EdgeInsets.only(left: 56, right: 8),
              child: Row(children: [
                Expanded(
                  child: Slider(
                    value: v,
                    min: 0.1,
                    divisions: 18,
                    label: '${(v * 100).round()} %',
                    onChanged: (x) => setState(() {
                      onOpacity(key, x);
                      onSet?.call(x);
                    }),
                  ),
                ),
                SizedBox(width: 44, child: Text('${(v * 100).round()} %', style: Theme.of(context).textTheme.bodySmall)),
                ...extra,
              ]),
            );
          }

          Widget layerTile(WmpLayer l, int depth) {
            final entry = manifest!.legend.where((e) => e.layerUid == l.uid).firstOrNull;
            final items = entry?.items ?? const [];
            final swatch = entry?.symbolId != null ? symbols[entry!.symbolId] as Map? : null;
            return Padding(
              padding: EdgeInsets.only(left: 16.0 * depth),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(
                  dense: true,
                  onTap: () => setState(() => onToggle(l.uid, !visibleOf(l.uid))),
                  trailing: switches(l.uid, visibleOf(l.uid), (v) => onToggle(l.uid, v)),
                  leading: swatch != null
                      ? LegendSwatch(swatch.cast<String, dynamic>(), geometry: l.geometryType)
                      : Icon(_kindIcon(l), size: 20),
                  title: Text(entry?.label.isNotEmpty == true ? entry!.label : l.name),
                  subtitle: Text([
                    if (l.isRasterTiles) 'offline tiles' else (l.geometryType ?? l.kind),
                    if (l.featureCount != null) '${l.featureCount} features',
                    if (l.description.isNotEmpty) l.description,
                  ].join(' · ')),
                ),
                fader(l.uid),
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
          return ListView(controller: controller, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xl), children: [
            SheetHeader(title: tr('Layers & legend'), subtitle: tr('Top of each list is drawn on top')),
            if (data.isNotEmpty) ...[
              SectionLabel(tr('Data layers'), trailing: Tag(tr('Map intelligence'))),
              Panel(children: [
                for (final d in data)
                  ListTile(
                    dense: true,
                    leading: Icon(d.below() ? Icons.flip_to_back : Icons.flip_to_front, size: 20),
                    title: Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(d.below() ? tr('Below my maps: project and files stay visible') : tr('On top of my maps')),
                    trailing: IconButton(
                      icon: Icon(d.below() ? Icons.arrow_upward : Icons.arrow_downward, size: 20),
                      tooltip: d.below() ? tr('Move on top of my maps') : tr('Move below my maps'),
                      onPressed: () => setState(() => d.onBelow(!d.below())),
                    ),
                    onTap: () => setState(() => d.onBelow(!d.below())),
                  ),
              ]),
            ],
            if (reference.isNotEmpty) ...[
              SectionLabel(tr('Roads & rivers'), trailing: Tag(tr('OpenStreetMap · online'))),
              Panel(children: [
                for (final r in reference)
                  ListTile(
                    dense: true,
                    leading: Icon(r.icon, size: 20),
                    title: Text(r.title),
                    subtitle: Text(below.contains(r.id) ? tr('Below the project') : tr('On top of the project')),
                    onTap: () => setState(() => r.onToggle(!r.visible())),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        icon: Icon(below.contains(r.id) ? Icons.vertical_align_top : Icons.vertical_align_bottom, size: 20),
                        tooltip: below.contains(r.id) ? tr('Move on top of the project') : tr('Move below the project'),
                        onPressed: () => setState(() => below.contains(r.id) ? below.remove(r.id) : below.add(r.id)),
                      ),
                      Switch(value: r.visible(), onChanged: (v) => setState(() => r.onToggle(v))),
                    ]),
                  ),
              ]),
            ],
            if (m != null) ...[
              SectionLabel(
                m.legendTitle.isNotEmpty ? m.legendTitle : m.projectName,
                trailing: Tag(trf('{n} layers', {'n': m.layers.length})),
                padding: const EdgeInsets.fromLTRB(4, Space.s, 0, Space.s),
              ),
              Panel(children: [
                // whole project at once: hide it to see the basemap, or fade it to read roads under it
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.layers_outlined, size: 20),
                  title: Text(tr('Whole project')),
                  subtitle: Text(tr('Show, hide or fade all project layers')),
                  onTap: () => setState(() {
                    final v = !m.layers.any((l) => visibleOf(l.uid));
                    for (final l in m.layers) {
                      onToggle(l.uid, v);
                    }
                  }),
                  trailing: switches(kProjectKey, m.layers.any((l) => visibleOf(l.uid)), (v) {
                    for (final l in m.layers) {
                      onToggle(l.uid, v);
                    }
                  }),
                ),
                if (tuning.contains(kProjectKey) && onOpacity != null)
                  fader(kProjectKey, onSet: (x) {
                    for (final l in m.layers) {
                      onOpacity(l.uid, x);
                    }
                  }),
                ...walk(m.layerTree, 0),
              ]),
            ],
            if (overlays.isNotEmpty) ...[
              SectionLabel(tr('My data'), trailing: Tag(tr('Files opened on this device'))),
              Panel(divided: false, children: [
              for (final (i, o) in shown.indexed) ...[
                ListTile(
                  dense: true,
                  onTap: () => setState(() => onOverlayToggle?.call(o.id, !(overlayVisible?.call(o.id) ?? true))),
                  trailing: switches(o.id, overlayVisible?.call(o.id) ?? true, (v) => onOverlayToggle?.call(o.id, v)),
                  leading: o.kind == OverlayKind.geopdf
                      ? const Icon(Icons.picture_as_pdf_outlined, size: 20)
                      : Icon(Icons.circle, size: 16, color: Color(parseWmpColor(o.color) ?? 0xFFE53935)),
                  title: Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(o.kind == OverlayKind.geopdf ? tr('PDF map · drawn below project layers') : '${o.featureCount} features · ${o.sourceFile}'),
                ),
                fader(o.id, extra: [
                  if (onOverlayOrder != null) ...[
                    IconButton(
                      icon: const Icon(Icons.arrow_upward, size: 20),
                      tooltip: tr('Move up'),
                      onPressed: i == 0 ? null : () => setState(() => shown.insert(i - 1, shown.removeAt(i))),
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 20),
                      tooltip: tr('Move down'),
                      onPressed: i == shown.length - 1 ? null : () => setState(() => shown.insert(i + 1, shown.removeAt(i))),
                    ),
                  ],
                ]),
              ],
              ]),
            ],
            if (userLayers.isNotEmpty) ...[
              SectionLabel(tr('Created in WanoMaps'), trailing: Tag(tr('Markers, drawings and GPS tracks'))),
              Panel(children: [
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
              ]),
            ],
            if (m == null && overlays.isEmpty && userLayers.isEmpty)
              StateMessage(kind: StateKind.empty, title: tr('Nothing on the map yet'), message: tr('Open a project or file in Workspace.')),
          ]);
        },
      ),
    ),
  );
  if (onReferenceOrder != null && !setEquals(below, {for (final r in reference) if (r.below) r.id})) onReferenceOrder(below);
  final bottomFirst = shown.reversed.toList();
  if (onOverlayOrder != null && [for (final o in bottomFirst) o.id].join('|') != [for (final o in overlays) o.id].join('|')) {
    onOverlayOrder(bottomFirst);
  }
}

/// An OpenStreetMap reference layer in the panel: switch, and above or below the project.
class RefLayerEntry {
  const RefLayerEntry({required this.id, required this.icon, required this.title, required this.below, required this.visible, required this.onToggle});
  final String id, title;
  final IconData icon;
  final bool below;
  final bool Function() visible;
  final void Function(bool) onToggle;
}

/// A Map intelligence overlay that can be drawn above or below the project and imported files; the
/// change is applied to the map at once.
class DataLayerEntry {
  const DataLayerEntry({required this.title, required this.below, required this.onBelow});
  final String title;
  final bool Function() below;
  final void Function(bool) onBelow;
}

/// Opacity key of the "whole project" row (its value is only remembered for the slider).
const kProjectKey = '__project__';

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
