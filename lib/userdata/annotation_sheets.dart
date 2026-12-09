import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../intel/area_report_sheet.dart';
import '../app/settings.dart';
import '../geo/geodesy.dart';
import '../geo/spatial.dart';
import '../geo/utm.dart';
import '../gps/location.dart';
import '../map/map_images.dart';
import 'annotation.dart';
import 'marker_photos.dart';
import 'export_ui.dart';
import 'providers.dart';
import '../app/i18n.dart';

String _stamp(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// Edit name, category/symbol/colour (markers) or colour/width/opacity (drawings), description and
/// notes. Works on a copy; returns it, or null when cancelled.
Future<Annotation?> showAnnotationForm(BuildContext context, Annotation original, {required String title}) async {
  final photos = ProviderScope.containerOf(context, listen: false).read(annotationsProvider.notifier);
  final draft = Annotation.fromJson(original.toJson());
  final result = await _annotationSheet(context, draft, title: title);
  // photo files: added then cancelled, or removed then saved, are not kept
  final keep = (result ?? original).photos.toSet();
  for (final f in {...original.photos, ...draft.photos}) {
    if (!keep.contains(f)) photos.deletePhotoFile(f);
  }
  return result;
}

Future<Annotation?> _annotationSheet(BuildContext context, Annotation a, {required String title}) {
  final name = TextEditingController(text: a.name);
  final desc = TextEditingController(text: a.description);
  final notes = TextEditingController(text: a.notes);
  final fields = [for (final e in a.attributes.entries) (TextEditingController(text: e.key), TextEditingController(text: e.value))];
  return showModalBottomSheet<Annotation>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: StatefulBuilder(builder: (c, setState) {
        final t = Theme.of(c).textTheme;
        Widget label(String s) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(tr(s), style: t.labelLarge));
        final isMarker = a.kind == AnnotationKind.marker;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: t.titleLarge),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Name'), hintText: a.displayName, border: const OutlineInputBorder()),
              ),
              if (isMarker) ...[
                label('Category'),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final cat in kMarkerCategories)
                    ChoiceChip(
                      avatar: MarkerSymbolIcon(symbol: cat.symbol, color: cat.color, size: 18),
                      label: Text(tr(cat.label)),
                      selected: a.category == cat.id,
                      onSelected: (_) => setState(() {
                        // picking a category applies its default look; symbol/colour can still be changed
                        a.category = cat.id;
                        a.symbol = cat.symbol;
                        a.color = cat.color;
                      }),
                    ),
                ]),
                // symbols fold away: the category default is used unless another one is picked
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    leading: MarkerSymbolIcon(symbol: a.symbol, color: a.color, size: 28),
                    title: Text(tr('Symbol')),
                    subtitle: Text(a.symbol == categoryOf(a.category).symbol ? tr('Category default · tap to choose another') : tr('Chosen symbol · tap to change')),
                    childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (a.symbol != categoryOf(a.category).symbol)
                        TextButton.icon(
                          icon: const Icon(Icons.undo, size: 18),
                          label: Text(tr('Use the category default')),
                          onPressed: () => setState(() => a.symbol = categoryOf(a.category).symbol),
                        ),
                      _SymbolGrid(ids: kMarkerSymbols, selected: a.symbol, color: a.color, onPick: (s) => setState(() => a.symbol = s)),
                      for (final (group, ids) in kMarkerIconGroups)
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(tr(group), style: t.labelLarge),
                          trailing: ids.contains(a.symbol) ? MarkerSymbolIcon(symbol: a.symbol, color: a.color, size: 20) : null,
                          initiallyExpanded: ids.contains(a.symbol),
                          childrenPadding: const EdgeInsets.only(bottom: 8),
                          expandedAlignment: Alignment.centerLeft,
                          children: [_SymbolGrid(ids: ids, selected: a.symbol, color: a.color, onPick: (s) => setState(() => a.symbol = s))],
                        ),
                    ],
                  ),
                ),
              ],
              label('Colour'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final col in kAnnotationColors)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => a.color = col),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: hexColor(col),
                        shape: BoxShape.circle,
                        border: Border.all(color: a.color == col ? Theme.of(c).colorScheme.primary : Colors.black26, width: a.color == col ? 3 : 1),
                      ),
                    ),
                  ),
              ]),
              if (!isMarker && a.geometryType != 'Point') ...[
                label('Line width ${a.lineWidth.toStringAsFixed(0)} px'),
                Slider(value: a.lineWidth.clamp(1, 12), min: 1, max: 12, divisions: 11, onChanged: (v) => setState(() => a.lineWidth = v)),
              ],
              if (!isMarker && a.geometryType == 'Polygon') ...[
                label('Fill opacity ${(a.fillOpacity * 100).round()} %'),
                Slider(value: a.fillOpacity.clamp(0, 1), divisions: 20, onChanged: (v) => setState(() => a.fillOpacity = v)),
              ],
              if (isMarker && a.geometryType == 'Point') ...[
                label('Photos'),
                MarkerPhotoStrip(annotation: a, onChanged: () => setState(() {})),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: desc,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Description'), border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                minLines: 2,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Notes'), border: OutlineInputBorder()),
              ),
              label('Fields'),
              for (final (i, (k, v)) in fields.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: k,
                        maxLength: 40,
                        decoration: InputDecoration(labelText: tr('Field'), counterText: '', border: const OutlineInputBorder(), isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: v,
                        maxLength: 200,
                        decoration: InputDecoration(labelText: tr('Value'), counterText: '', border: const OutlineInputBorder(), isDense: true),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: tr('Remove field'),
                      onPressed: () => setState(() => fields.removeAt(i)),
                    ),
                  ]),
                ),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(tr('Add field')),
                onPressed: () => setState(() => fields.add((TextEditingController(), TextEditingController()))),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    a
                      ..name = name.text.trim()
                      ..description = desc.text.trim()
                      ..notes = notes.text.trim()
                      ..attributes = {
                        for (final (k, v) in fields)
                          if (k.text.trim().isNotEmpty) k.text.trim(): v.text.trim(),
                      };
                    Navigator.pop(c, a);
                  },
                  child: Text(tr('Save')),
                ),
              ]),
            ]),
          ),
        );
      }),
    ),
  );
}

/// New marker at [lonLat] (crosshair, GPS fix or typed coordinate); [notes] records where the
/// position came from.
Future<Annotation?> addMarkerAt(BuildContext context, WidgetRef ref, List<double> lonLat, {String notes = '', List<String> photos = const []}) async {
  final cat = kMarkerCategories.first;
  final draft = Annotation(
    id: newId(),
    kind: AnnotationKind.marker,
    geometryType: 'Point',
    coordinates: [lonLat],
    category: cat.id,
    symbol: cat.symbol,
    color: cat.color,
    notes: notes,
    photos: [...photos],
  );
  final a = await showAnnotationForm(context, draft, title: tr('New marker'));
  if (a == null) return null;
  ref.read(annotationsProvider.notifier).upsert(a);
  return a;
}

enum AnnotationAction { editShape, moveToCenter, zoomTo }

/// Details of a marker / drawing / saved measurement, with edit, navigate, export and delete.
/// Map-related actions are returned to the caller.
Future<AnnotationAction?> showAnnotationDetails(BuildContext context, WidgetRef ref, String id) {
  return showModalBottomSheet<AnnotationAction>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => Consumer(builder: (c, ref, _) {
      final a = ref.watch(annotationsProvider).where((x) => x.id == id).firstOrNull;
      if (a == null) return SizedBox(height: 80, child: Center(child: Text(tr('Deleted'))));
      final dms = ref.watch(settingsProvider).coordFormat == 'dms';
      final gps = ref.watch(locationProvider);
      final t = Theme.of(c).textTheme;
      final isPoint = a.geometryType == 'Point';
      final pt = isPoint ? a.point : null;
      final here = gps.position == null ? null : [gps.position!.longitude, gps.position!.latitude];
      Widget row(String k, String v, {bool copy = false}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 112, child: Text(k, style: t.bodySmall)),
              Expanded(child: SelectableText(v)),
              if (copy)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy, size: 18),
                  tooltip: tr('Copy'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: v));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copied'))));
                  },
                ),
            ]),
          );
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.92,
        builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Row(children: [
            if (a.kind == AnnotationKind.marker)
              MarkerSymbolIcon(symbol: a.symbol, color: a.color, size: 30)
            else
              Icon(
                  a.kind == AnnotationKind.measurement
                      ? Icons.straighten
                      : (a.geometryType == 'Polygon' ? Icons.pentagon_outlined : (isPoint ? Icons.place_outlined : Icons.timeline)),
                  color: hexColor(a.color)),
            const SizedBox(width: 12),
            Expanded(child: Text(a.displayName, style: t.titleLarge)),
          ]),
          Text(
              switch (a.kind) {
                AnnotationKind.marker => tr(categoryOf(a.category).label),
                AnnotationKind.drawing => 'Drawing',
                AnnotationKind.measurement => 'Saved measurement',
              },
              style: t.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(tr('Edit')),
              onPressed: () async {
                final e = await showAnnotationForm(c, a, title: 'Edit ${a.displayName}');
                if (e != null) ref.read(annotationsProvider.notifier).upsert(e);
              },
            ),
            if (pt != null)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.navigation_outlined, size: 18),
                label: Text(tr('Navigate')),
                onPressed: () => _navigate(context, pt, a.displayName),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.center_focus_strong_outlined, size: 18),
              label: Text(tr('Show')),
              onPressed: () => Navigator.pop(c, AnnotationAction.zoomTo),
            ),
            OutlinedButton.icon(
              icon: Icon(isPoint ? Icons.open_with : Icons.edit_location_alt_outlined, size: 18),
              label: Text(tr(isPoint ? 'Move to centre' : 'Edit shape')),
              onPressed: () => Navigator.pop(c, isPoint ? AnnotationAction.moveToCenter : AnnotationAction.editShape),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(tr('Export')),
              onPressed: () => exportUserData(context, annotations: [a], baseName: a.displayName),
            ),
            OutlinedButton.icon(
              icon: Icon(Icons.delete_outline, size: 18, color: Theme.of(c).colorScheme.error),
              label: Text(tr('Delete'), style: TextStyle(color: Theme.of(c).colorScheme.error)),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: c,
                  builder: (d) => AlertDialog(
                    title: Text('Delete "${a.displayName}"?'),
                    content: Text(tr('It is removed from this device. This cannot be undone.')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Delete'))),
                    ],
                  ),
                );
                if (ok == true && c.mounted) {
                  ref.read(annotationsProvider.notifier).remove(a.id);
                  Navigator.pop(c);
                }
              },
            ),
          ]),
          if (pt != null && a.kind == AnnotationKind.marker) ...[
            const SizedBox(height: 12),
            MarkerPhotoStrip(annotation: a),
          ],
          const Divider(height: 24),
          if (pt != null) ...[
            row('Latitude', formatCoord(pt[1], true, dms), copy: true),
            row('Longitude', formatCoord(pt[0], false, dms), copy: true),
            row('UTM (WGS 84)', lonLatToUtm(pt[0], pt[1]).format(), copy: true),
            if (here != null) row('From you', '${formatDistance(distance(here, pt))} · bearing ${bearing(here, pt).round()}°'),
            if (here == null) row('From you', 'Turn on My location to see distance and bearing'),
          ],
          if (a.geometryType == 'LineString') row('Length', formatDistance(a.length)),
          if (a.geometryType == 'Polygon') ...[
            row('Area', formatArea(a.area)),
            if (geometryProblems('Polygon', [a.coordinates]).isNotEmpty)
              row('', tr('Geometry has errors: area may be wrong')),
            row('Perimeter', formatDistance(a.length)),
            row(tr('Markers inside'), summarizeInside([
              for (final m in ref.watch(annotationsProvider))
                if (m.geometryType == 'Point' && pointInPolygon(m.point, 'Polygon', [a.coordinates])) m.displayName
            ])),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.insights_outlined, size: 18),
                label: Text(tr('Area report: fire, rainfall, terrain')),
                onPressed: () => showAreaReport(context, name: a.displayName, type: 'Polygon', coordinates: [a.coordinates]),
              ),
            ),
          ],
          if (!isPoint) row('Vertices', '${a.coordinates.length}'),
          if (a.description.isNotEmpty) row('Description', a.description),
          if (a.notes.isNotEmpty) row('Notes', a.notes),
          for (final f in a.attributes.entries) row(f.key, f.value.isEmpty ? '—' : f.value),
          row('Created', _stamp(a.created)),
          if (a.modified.difference(a.created).inSeconds.abs() > 10) row('Modified', _stamp(a.modified)),
        ]),
      );
    }),
  );
}

/// Hand the destination to the phone's navigation app (geo: intent). Turn-by-turn guidance
/// itself is the other app's job; the in-app route preview is under Route.
Future<void> _navigate(BuildContext context, List<double> lonLat, String label) async {
  final lat = lonLat[1].toStringAsFixed(7), lon = lonLat[0].toStringAsFixed(7);
  final geo = Uri.parse('geo:$lat,$lon?q=$lat,$lon(${Uri.encodeComponent(label)})');
  var ok = false;
  try {
    ok = await launchUrl(geo, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok) {
    try {
      ok = await launchUrl(Uri.parse('https://www.openstreetmap.org/directions?to=$lat%2C$lon'), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('No navigation or browser app found on this device.'))));
  }
}

/// Square buttons, one per marker symbol, in the marker colour.
class _SymbolGrid extends StatelessWidget {
  const _SymbolGrid({required this.ids, required this.selected, required this.color, required this.onPick});
  final List<String> ids;
  final String selected, color;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final s in ids)
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onPick(s),
          child: Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: s == selected ? cs.secondaryContainer : null,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: s == selected ? cs.primary : cs.outlineVariant, width: s == selected ? 2 : 1),
            ),
            child: MarkerSymbolIcon(symbol: s, color: color, size: 30),
          ),
        ),
    ]);
  }
}
