import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'annotation.dart';
import 'export.dart';
import 'track.dart';
import '../app/i18n.dart';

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
  final fmt = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text('Export ${[
            if (annotations.isNotEmpty) '${annotations.length} marker/drawing(s)',
            if (tracks.isNotEmpty) '${tracks.length} track(s)',
          ].join(' + ')}'),
          subtitle: Text(tr('Choose a format')),
        ),
        for (final (id, label, sub) in const [
          ('gpx', 'GPX', 'GPS apps and devices · points, lines, tracks'),
          ('kml', 'KML', 'Google Earth · keeps colours'),
          ('kmz', 'KMZ', 'Zipped KML'),
          ('geojson', 'GeoJSON', 'GIS software (QGIS…) · keeps all attributes'),
        ])
          ListTile(leading: const Icon(Icons.file_download_outlined), title: Text(label), subtitle: Text(sub), onTap: () => Navigator.pop(c, id)),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (fmt == null || !context.mounted) return;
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
