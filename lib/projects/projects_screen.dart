import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app.dart';
import '../app/settings.dart';
import '../map/offline_basemaps.dart';
import '../overlays/geo_parsers.dart' show GeoParseException;
import '../overlays/overlay_store.dart';
import '../pdf/pdf_reader_screen.dart';
import 'import_service.dart';
import 'project_library.dart';

String humanBytes(int n) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var v = n.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return i == 0 ? '$n B' : '${v.toStringAsFixed(1)} ${units[i]}';
}

const kOpenableExtensions = ['wmp', 'pdf', 'kml', 'kmz', 'gpx', 'geojson', 'json', 'mbtiles'];

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider).value ?? const <ProjectSummary>[];
    final overlays = ref.watch(overlaysProvider).value ?? const <OverlayItem>[];
    final hasBasemaps = (ref.watch(offlineBasemapsProvider).value ?? const []).isNotEmpty;
    final mapData = overlays.where((o) => o.onMap).toList();
    final docs = overlays.where((o) => !o.onMap).toList();
    final t = Theme.of(context).textTheme;
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          child: Text(text, style: t.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Library')),
      floatingActionButton: FloatingActionButton.extended(
        shape: const StadiumBorder(),
        onPressed: () => openAnyFile(context, ref),
        icon: const Icon(Icons.file_open_outlined),
        label: const Text('Open file'),
      ),
      body: projects.isEmpty && overlays.isEmpty && !hasBasemaps
          ? const _EmptyLibrary()
          : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 96), children: [
              if (projects.isNotEmpty) header('Projects'),
              for (final s in projects) Padding(padding: const EdgeInsets.only(bottom: 8), child: _ProjectCard(s)),
              if (mapData.isNotEmpty) header('Maps & GPS data'),
              for (final o in mapData) _OverlayTile(o),
              if (docs.isNotEmpty) header('Documents'),
              for (final o in docs) _OverlayTile(o),
              const _OfflineBasemapsSection(),
            ]),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.layers_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text('Nothing here yet', style: t.titleLarge),
          const SizedBox(height: 8),
          Text('Open a WanoMaps project (.wmp), a PDF map or document, or GPS data (KML, KMZ, GPX, GeoJSON). '
              'Everything is stored on this device and works offline.', textAlign: TextAlign.center, style: t.bodyMedium),
        ]),
      ),
    );
  }
}

class _OverlayTile extends ConsumerWidget {
  const _OverlayTile(this.o);
  final OverlayItem o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (icon, subtitle) = switch (o.kind) {
      OverlayKind.vector => (Icons.place_outlined, '${o.featureCount} features · ${o.sourceFile}'),
      OverlayKind.geopdf => (Icons.map_outlined, 'PDF map · ${o.pageCount} page(s)'),
      OverlayKind.pdf => (Icons.picture_as_pdf_outlined, 'PDF · ${o.pageCount} page(s)'),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(o.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle),
        onTap: () => o.onMap ? showOnMap(ref, o) : PdfReaderScreen.open(context, o.pdfPath, o.name),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'map') showOnMap(ref, o);
            if (v == 'read') PdfReaderScreen.open(context, o.pdfPath, o.name);
            if (v == 'notes') _showNotes(context, o);
            if (v == 'remove') await _remove(context, ref, o);
          },
          itemBuilder: (_) => [
            if (o.onMap) const PopupMenuItem(value: 'map', child: Text('Show on map')),
            if (o.kind != OverlayKind.vector) const PopupMenuItem(value: 'read', child: Text('Read document')),
            if (o.notes.isNotEmpty) const PopupMenuItem(value: 'notes', child: Text('Import notes')),
            const PopupMenuItem(value: 'remove', child: Text('Remove from device')),
          ],
        ),
      ),
    );
  }
}

void showOnMap(WidgetRef ref, OverlayItem o) {
  final b = o.bbox;
  if (b != null) ref.read(focusBoundsProvider.notifier).state = (id: o.id, bounds: [b.west, b.south, b.east, b.north]);
  ref.read(hiddenOverlaysProvider.notifier).toggle(o.id, true);
  ref.read(currentTabProvider.notifier).state = 0;
}

void _showNotes(BuildContext context, OverlayItem o) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        for (final n in o.notes) ListTile(leading: const Icon(Icons.info_outline), title: Text(n)),
      ]),
    );

Future<void> _remove(BuildContext context, WidgetRef ref, OverlayItem o) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Remove from device?'),
      content: Text('"${o.name}" will be removed from WanoMaps. The original file is not affected.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
      ],
    ),
  );
  if (ok != true) return;
  (await ref.read(overlayStoreProvider.future)).remove(o);
  ref.invalidate(overlaysProvider);
}

/// One entry point for every supported file type.
Future<void> openAnyFile(BuildContext context, WidgetRef ref) async {
  final picked = await FilePicker.pickFiles(type: FileType.any);
  final path = picked.isEmpty ? null : picked.single.path;
  if (path == null || !context.mounted) return;
  final ext = path.toLowerCase().split('.').last;
  if (ext == 'wmp') return importFromDevice(context, ref, path);
  if (ext == 'mbtiles') return _importBasemap(context, ref, path);
  if (!kOpenableExtensions.contains(ext)) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Supported: .wmp projects, PDF, KML, KMZ, GPX, GeoJSON, raster MBTiles (offline basemap). '
            'Aerial photos (ECW, GeoTIFF…) go into a project with WanoMaps Builder.')));
    return;
  }
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(content: Row(children: [
      const CircularProgressIndicator(),
      const SizedBox(width: 16),
      Expanded(child: Text(ext == 'pdf' ? 'Opening the PDF…' : 'Reading the file…')),
    ])),
  );
  final store = await ref.read(overlayStoreProvider.future);
  OverlayItem? item;
  String? error;
  try {
    item = ext == 'pdf' ? await store.importPdf(path) : await store.importVector(path);
  } on GeoParseException catch (e) {
    error = e.message;
  } on FormatException catch (e) {
    error = e.message;
  } catch (e) {
    error = 'The file could not be opened ($e).';
  }
  if (!context.mounted) return;
  Navigator.of(context).pop();
  ref.invalidate(overlaysProvider);
  if (error != null || item == null) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cannot open file'),
        content: Text(error ?? 'Unknown error'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    return;
  }
  final opened = item;
  if (opened.notes.isNotEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(opened.notes.first)));
  }
  if (opened.onMap) {
    showOnMap(ref, opened);
  } else {
    await PdfReaderScreen.open(context, opened.pdfPath, opened.name);
  }
}

/// A raster MBTiles file becomes an offline basemap (Map → Basemap → Offline).
Future<void> _importBasemap(BuildContext context, WidgetRef ref, String path) async {
  final store = await ref.read(offlineBasemapStoreProvider.future);
  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(content: Row(children: [
      CircularProgressIndicator(),
      SizedBox(width: 16),
      Expanded(child: Text('Copying the offline basemap…')),
    ])),
  );
  String? error;
  String? id;
  try {
    // copying can take a while for large tilesets: off the UI thread
    final b = await Isolate.run(() => store.import(path));
    id = 'offline-${b.id}';
  } on FormatException catch (e) {
    error = e.message;
  } catch (e) {
    error = 'The file could not be opened ($e).';
  }
  if (!context.mounted) return;
  Navigator.of(context).pop();
  if (error != null) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cannot use this MBTiles file'),
        content: Text(error!),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    return;
  }
  ref.invalidate(offlineBasemapsProvider);
  ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: id));
  ref.read(currentTabProvider.notifier).state = 0;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Offline basemap added and selected')));
}

class _OfflineBasemapsSection extends ConsumerWidget {
  const _OfflineBasemapsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(offlineBasemapsProvider).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
        child: Text('Offline basemaps', style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      ),
      for (final b in list)
        Card(
          child: ListTile(
            leading: const Icon(Icons.download_done),
            title: Text(b.name),
            subtitle: Text('Raster MBTiles · zoom ${b.minZoom}–${b.maxZoom}'),
            onTap: () {
              ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: 'offline-${b.id}'));
              ref.read(currentTabProvider.notifier).state = 0;
            },
            trailing: IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: Text('Remove "${b.name}"?'),
                    content: const Text('The copy on this phone is deleted. The original file is not touched.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
                    ],
                  ),
                );
                if (ok != true) return;
                final s = ref.read(settingsProvider);
                if (s.basemap == 'offline-${b.id}') ref.read(settingsProvider.notifier).update((x) => x.copyWith(basemap: 'osm'));
                (await ref.read(offlineBasemapStoreProvider.future)).remove(b);
                ref.invalidate(offlineBasemapsProvider);
              },
            ),
          ),
        ),
    ]);
  }
}

class _ProjectCard extends ConsumerWidget {
  const _ProjectCard(this.s);
  final ProjectSummary s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final thumb = s.thumbnailFile;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openProject(ref, s),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 64,
                height: 64,
                child: thumb != null
                    ? Image.file(File(thumb), fit: BoxFit.cover)
                    : ColoredBox(color: scheme.primaryContainer, child: Icon(Icons.map_outlined, color: scheme.onPrimaryContainer)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.name, style: Theme.of(context).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text('${s.layers} layers · ${s.features} features · ${humanBytes(s.packageSize)}',
                    style: Theme.of(context).textTheme.bodySmall),
                Wrap(spacing: 6, children: [
                  if (s.documents > 0) Chip(label: Text('${s.documents} docs'), visualDensity: VisualDensity.compact),
                  if (s.tilesets > 0) const Chip(label: Text('Offline tiles'), visualDensity: VisualDensity.compact),
                  if (s.problems > 0)
                    ActionChip(
                      avatar: const Icon(Icons.info_outline, size: 16),
                      label: Text('${s.problems} notes'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showReport(context, s.name, s.report),
                    ),
                ]),
              ]),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'info') showProjectInfo(context, s);
                if (v == 'report') showReport(context, s.name, s.report);
                if (v == 'remove') await removeProject(context, ref, s);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'info', child: Text('Project info')),
                PopupMenuItem(value: 'report', child: Text('Import report')),
                PopupMenuItem(value: 'remove', child: Text('Remove from device')),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

void openProject(WidgetRef ref, ProjectSummary s) {
  ref.read(libraryProvider).value?.touch(s);
  ref.read(openProjectProvider.notifier).state = s;
  ref.read(currentTabProvider.notifier).state = 0; // Maps
}

Future<void> importFromDevice(BuildContext context, WidgetRef ref, String path) async {
  final library = await ref.read(libraryProvider.future);
  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(content: Row(children: [
      CircularProgressIndicator(),
      SizedBox(width: 16),
      Expanded(child: Text('Checking and unpacking the project…')),
    ])),
  );
  final root = library.root;
  final result = await Isolate.run(() => importWmp(path, root));
  if (!context.mounted) return;
  Navigator.of(context).pop();
  ref.invalidate(projectsProvider);
  final name = result.success ? 'Project imported' : 'Import failed';
  await showReport(context, name, result.items);
  if (result.success) {
    final list = await ref.read(projectsProvider.future);
    final s = list.where((p) => p.uid == result.projectUid).firstOrNull;
    if (s != null) openProject(ref, s);
  }
}

Future<void> removeProject(BuildContext context, WidgetRef ref, ProjectSummary s) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Remove project?'),
      content: Text('"${s.name}" will be removed from this device. The original .wmp file is not affected.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
      ],
    ),
  );
  if (ok != true) return;
  (await ref.read(libraryProvider.future)).remove(s);
  if (ref.read(openProjectProvider)?.uid == s.uid) ref.read(openProjectProvider.notifier).state = null;
  ref.invalidate(projectsProvider);
}

void showProjectInfo(BuildContext context, ProjectSummary s) {
  final rows = <(String, String)>[
    ('Name', s.name),
    if (s.description.isNotEmpty) ('Description', s.description),
    if (s.author.isNotEmpty) ('Author', s.author),
    ('Layers', '${s.layers}'),
    ('Features', '${s.features}'),
    ('Documents', '${s.documents}'),
    ('Offline tilesets', '${s.tilesets}'),
    ('Source CRS', s.sourceCrs.isEmpty ? '—' : s.sourceCrs),
    ('Data CRS', 'EPSG:4326 (WGS 84)'),
    ('Package', '${s.sourceFile} · ${humanBytes(s.packageSize)}'),
    ('Format', '${s.json['format_version']} · ${s.json['generator']}'),
    if (s.importedAt != null) ('Imported', s.importedAt!.toLocal().toString().split('.').first),
    if (s.lastOpened != null) ('Last opened', s.lastOpened!.toLocal().toString().split('.').first),
    ('Offline', 'Yes — all packaged data are stored on this device'),
  ];
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      for (final (k, v) in rows) ListTile(dense: true, title: Text(k), subtitle: Text(v)),
    ]),
  );
}

Future<void> showReport(BuildContext context, String title, List<ImportItem> items) {
  IconData icon(ImportStatus s) => switch (s) {
        ImportStatus.loaded => Icons.check_circle_outline,
        ImportStatus.skipped => Icons.info_outline,
        ImportStatus.error => Icons.error_outline,
      };
  Color color(ImportStatus s) => switch (s) {
        ImportStatus.loaded => Colors.green.shade700,
        ImportStatus.skipped => Colors.orange.shade800,
        ImportStatus.error => Theme.of(context).colorScheme.error,
      };
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (_, controller) => ListView(controller: controller, padding: const EdgeInsets.only(bottom: 24), children: [
        ListTile(title: Text(title, style: Theme.of(context).textTheme.titleLarge),
            subtitle: const Text('Every component of the package and what happened to it')),
        for (final i in items)
          ListTile(leading: Icon(icon(i.status), color: color(i.status)), title: Text(i.component), subtitle: Text(i.message)),
      ]),
    ),
  );
}
