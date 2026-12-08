import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'annotation.dart';
import 'export.dart';
import 'track.dart';
import '../app/i18n.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../geo/geodesy.dart';

/// Ask for a format, then let the user pick where to save (Android's system "Save to" dialog:
/// Downloads, Drive, another app…). Nothing is uploaded by the app itself.
Future<void> exportUserData(
  BuildContext context, {
  List<Annotation> annotations = const [],
  List<Track> tracks = const [],
  required String baseName,
}) async {
  if (annotations.isEmpty && tracks.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Nothing to export yet.'))));
    return;
  }
  final picked = await showModalBottomSheet<(String, List<Annotation>, List<Track>)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => _ExportSheet(annotations: annotations, tracks: tracks),
  );
  if (picked == null || !context.mounted) return;
  final (fmt, chosenAnns, chosenTracks) = picked;
  annotations = chosenAnns;
  tracks = chosenTracks;
  final withPoints = [for (final t in tracks) (t, t.points())];
  final safe = baseName.replaceAll(RegExp(r'[^\w\- ]+'), '_').trim();
  final name = '${safe.isEmpty ? 'wanomaps' : safe}.$fmt';
  late final Uint8List bytes;
  late final String mime;
  switch (fmt) {
    case 'gpx':
      bytes = utf8.encode(toGpx(annotations: annotations, tracks: withPoints));
      mime = 'application/gpx+xml';
    case 'kml':
      bytes = utf8.encode(toKml(annotations: annotations, tracks: withPoints, name: baseName));
      mime = 'application/vnd.google-earth.kml+xml';
    case 'kmz':
      bytes = toKmz(toKml(annotations: annotations, tracks: withPoints, name: baseName));
      mime = 'application/vnd.google-earth.kmz';
    default:
      bytes = utf8.encode(toGeoJson(annotations: annotations, tracks: withPoints));
      mime = 'application/geo+json';
  }
  try {
    final uri = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime, dialogTitle: 'Save $name');
    if (uri != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved $name')));
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $e')));
  }
}

/// Choose what goes into the file — all, one date, one type, or single items — and the format.
/// The summary line always says exactly what will be exported.
class _ExportSheet extends StatefulWidget {
  const _ExportSheet({required this.annotations, required this.tracks});
  final List<Annotation> annotations;
  final List<Track> tracks;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  late final Set<String> _chosen = {for (final a in widget.annotations) 'a:${a.id}', for (final t in widget.tracks) 't:${t.id}'};
  DateTime? _day; // null = all dates

  bool _onDay(DateTime? t) => _day == null || exportDay(t) == _day;
  List<Annotation> get _anns => [for (final a in widget.annotations) if (_onDay(a.created) && _chosen.contains('a:${a.id}')) a];
  List<Track> get _tracks => [for (final t in widget.tracks) if (_onDay(t.start) && _chosen.contains('t:${t.id}')) t];

  // one switch per type: Polygon / LineString / Point / track
  List<String> _keysOf(String type) => type == 'track'
      ? [for (final t in widget.tracks) if (_onDay(t.start)) 't:${t.id}']
      : [for (final a in widget.annotations) if (a.geometryType == type && _onDay(a.created)) 'a:${a.id}'];

  @override
  Widget build(BuildContext context) {
    final days = {
      for (final a in widget.annotations) ?exportDay(a.created),
      for (final t in widget.tracks) ?exportDay(t.start),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final anns = _anns, tracks = _tracks;
    final total = widget.annotations.length + widget.tracks.length;
    final theme = Theme.of(context);
    String date(DateTime d) => '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: total > 1 ? 0.8 : 0.5,
      maxChildSize: 0.95,
      builder: (_, sc) => Column(children: [
        Expanded(
          child: ListView(controller: sc, padding: const EdgeInsets.symmetric(horizontal: Space.l), children: [
            SheetHeader(title: tr('Export my data'), subtitle: tr('Choose what goes into the file')),
            if (total > 1) ...[
              if (days.length > 1)
                DropdownButtonFormField<DateTime?>(
                  initialValue: _day,
                  decoration: InputDecoration(labelText: tr('Date'), prefixIcon: const Icon(Icons.event_outlined)),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('All dates'))),
                    for (final d in days) DropdownMenuItem(value: d, child: Text(date(d))),
                  ],
                  onChanged: (d) => setState(() => _day = d),
                ),
              const SizedBox(height: Space.s),
              Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                for (final (type, label, icon) in [
                  ('Polygon', tr('Polygons'), Icons.pentagon_outlined),
                  ('LineString', tr('Lines'), Icons.timeline),
                  ('Point', tr('Markers'), Icons.place_outlined),
                  ('track', tr('Tracks'), Icons.route),
                ])
                  if (_keysOf(type) case final keys when keys.isNotEmpty)
                    FilterChip(
                      avatar: Icon(icon, size: 18),
                      label: Text('$label (${keys.where(_chosen.contains).length}/${keys.length})'),
                      selected: keys.every(_chosen.contains),
                      onSelected: (v) => setState(() => v ? _chosen.addAll(keys) : _chosen.removeAll(keys)),
                    ),
              ]),
              const SizedBox(height: Space.s),
              for (final a in widget.annotations)
                if (_onDay(a.created))
                  CheckboxListTile(
                    dense: true,
                    value: _chosen.contains('a:${a.id}'),
                    onChanged: (v) => setState(() => v! ? _chosen.add('a:${a.id}') : _chosen.remove('a:${a.id}')),
                    secondary: Icon(switch (a.geometryType) {
                      'Polygon' => Icons.pentagon_outlined,
                      'LineString' => Icons.timeline,
                      _ => Icons.place_outlined,
                    }, size: 20),
                    title: Text(a.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text([
                      if (a.measuredValue().isNotEmpty) a.measuredValue(),
                      date(a.created),
                    ].join(' · ')),
                  ),
              for (final t in widget.tracks)
                if (_onDay(t.start))
                  CheckboxListTile(
                    dense: true,
                    value: _chosen.contains('t:${t.id}'),
                    onChanged: (v) => setState(() => v! ? _chosen.add('t:${t.id}') : _chosen.remove('t:${t.id}')),
                    secondary: const Icon(Icons.route, size: 20),
                    title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text([formatDistance(t.meters), if (t.start != null) date(t.start!)].join(' · ')),
                  ),
            ],
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(trf('Will export: {what}', {'what': exportSummary(anns, tracks)}), style: theme.textTheme.titleSmall),
              const SizedBox(height: Space.s),
              Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                for (final (id, label, tip) in const [
                  ('gpx', 'GPX', 'GPS apps and devices · points, lines, tracks'),
                  ('kml', 'KML', 'Google Earth · keeps colours'),
                  ('kmz', 'KMZ', 'Zipped KML'),
                  ('geojson', 'GeoJSON', 'GIS software (QGIS…) · keeps all attributes'),
                ])
                  Tooltip(
                    message: tr(tip),
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: Text(label),
                      onPressed: anns.isEmpty && tracks.isEmpty ? null : () => Navigator.pop(context, (id, anns, tracks)),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}
