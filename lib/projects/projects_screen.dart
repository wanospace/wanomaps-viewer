import '../account/limits.dart';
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
import '../app/i18n.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../intel/intel_sheets.dart' show agoText;
import '../map/map_target.dart';
import '../userdata/annotation.dart';
import '../userdata/providers.dart';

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

enum _Sort { recent, name, size }

/// Workspace: shortcuts, projects (search and sort), files, recent field activity, offline basemaps.
class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key});

  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  final _q = TextEditingController();
  _Sort _sort = _Sort.recent;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(projectsProvider).value ?? const <ProjectSummary>[];
    final overlays = ref.watch(overlaysProvider).value ?? const <OverlayItem>[];
    final hasBasemaps = (ref.watch(offlineBasemapsProvider).value ?? const []).isNotEmpty;
    final recent = [...ref.watch(annotationsProvider)]..sort((a, b) => b.modified.compareTo(a.modified));
    final mapData = overlays.where((o) => o.onMap).toList();
    final docs = overlays.where((o) => !o.onMap).toList();
    final q = _q.text.trim().toLowerCase();
    final projects = all.where((p) => q.isEmpty || '${p.name} ${p.description} ${p.author}'.toLowerCase().contains(q)).toList();
    switch (_sort) {
      case _Sort.recent:
        break; // the library already lists the last opened first
      case _Sort.name:
        projects.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _Sort.size:
        projects.sort((a, b) => b.packageSize.compareTo(a.packageSize));
    }
    final last = all.firstOrNull;
    final empty = all.isEmpty && overlays.isEmpty && !hasBasemaps && recent.isEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Workspace'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xxl), children: [
        // shortcuts: the three things people come here for (equal height when a label wraps)
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _Shortcut(
              icon: Icons.map_outlined,
              label: last == null ? tr('Open the map') : tr('Continue map'),
              detail: last?.name ?? tr('No project yet'),
              onTap: () async {
                if (last != null && await mayOpenFile(context, ref, projectKey(last))) {
                  openProject(ref, last);
                } else if (last == null) {
                  ref.read(currentTabProvider.notifier).state = kTabMap;
                }
              },
            ),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: _Shortcut(
              icon: Icons.file_open_outlined,
              label: tr('Open file'),
              detail: 'WMP · PDF · KML · GPX',
              onTap: () => openAnyFile(context, ref),
            ),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: _Shortcut(
              icon: Icons.satellite_alt_outlined,
              label: tr('Map intelligence'),
              detail: tr('Fire, rain, land'),
              onTap: () {
                ref.read(currentTabProvider.notifier).state = kTabMap;
                ref.read(intelRequestProvider.notifier).state++;
              },
            ),
          ),
        ])),
        if (empty) ...[
          const SizedBox(height: Space.xl),
          StateMessage(
            kind: StateKind.empty,
            title: tr('Nothing here yet'),
            message: tr('Open a WanoMaps project (.wmp), a PDF map or document, or GPS data (KML, KMZ, GPX, GeoJSON). '
                'Everything is stored on this device and works offline.'),
            action: FilledButton.icon(
              onPressed: () => openAnyFile(context, ref),
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: Text(tr('Open file')),
            ),
          ),
        ],
        if (all.isNotEmpty) ...[
          SectionLabel(
            tr('Projects'),
            trailing: PopupMenuButton<_Sort>(
              tooltip: tr('Sort'),
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => [
                PopupMenuItem(value: _Sort.recent, child: Text(tr('Last opened'))),
                PopupMenuItem(value: _Sort.name, child: Text(tr('Name'))),
                PopupMenuItem(value: _Sort.size, child: Text(tr('Size'))),
              ],
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(tr(switch (_sort) { _Sort.recent => 'Last opened', _Sort.name => 'Name', _Sort.size => 'Size' }),
                    style: Theme.of(context).textTheme.labelMedium),
                const Icon(Icons.arrow_drop_down, size: 18),
              ]),
            ),
          ),
          if (all.length > 3) ...[
            TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 20), hintText: tr('Search projects')),
            ),
            const SizedBox(height: Space.s),
          ],
          if (projects.isEmpty) StateMessage(kind: StateKind.empty, compact: true, title: tr('No project matches.')),
          for (final s in projects) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: _ProjectCard(s)),
        ],
        if (mapData.isNotEmpty) ...[
          SectionLabel(tr('Maps & GPS data')),
          Panel(children: [for (final o in mapData) _OverlayTile(o)]),
        ],
        if (docs.isNotEmpty) ...[
          SectionLabel(tr('Documents')),
          Panel(children: [for (final o in docs) _OverlayTile(o)]),
        ],
        if (recent.isNotEmpty) ...[
          SectionLabel(tr('Recent field activity')),
          Panel(children: [
            for (final a in recent.take(5))
              ListTile(
                leading: Icon(switch (a.geometryType) {
                  'Point' => Icons.place_outlined,
                  'LineString' => Icons.timeline,
                  _ => Icons.pentagon_outlined,
                }),
                title: Text(a.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${tr(switch (a.kind) {
                  AnnotationKind.marker => 'Marker',
                  AnnotationKind.drawing => 'Drawing',
                  AnnotationKind.measurement => 'Measurement',
                })} · ${agoText(a.modified)}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  ref.read(mapTargetProvider.notifier).state = a.geometryType == 'Point'
                      ? MapTarget.point(a.point[0], a.point[1])
                      : MapTarget.geometry(a.geometry);
                  ref.read(currentTabProvider.notifier).state = kTabMap;
                },
              ),
          ]),
        ],
        const _OfflineBasemapsSection(),
      ]),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({required this.icon, required this.label, required this.detail, required this.onTap});
  final IconData icon;
  final String label, detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.m),
      children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: c.accent, size: 22),
          const SizedBox(height: Space.s),
          Text(label, style: t.titleSmall?.copyWith(height: 1.2), maxLines: 2, overflow: TextOverflow.ellipsis),
          const Spacer(),
          Text(detail, style: t.bodySmall?.copyWith(fontSize: 11.5, color: c.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
      ],
    );
  }
}

class _OverlayTile extends ConsumerWidget {
  const _OverlayTile(this.o);
  final OverlayItem o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (icon, subtitle) = switch (o.kind) {
      OverlayKind.vector => (Icons.place_outlined, '${trf('{n} features', {'n': o.featureCount})} · ${o.sourceFile}'),
      OverlayKind.geopdf => (Icons.map_outlined, trf('PDF map · {n} page(s)', {'n': o.pageCount})),
      OverlayKind.pdf => (Icons.picture_as_pdf_outlined, trf('PDF · {n} page(s)', {'n': o.pageCount})),
    };
    final locked = ref.watch(lockedFilesProvider).contains(overlayKey(o));
    Future<bool> may() => mayOpenFile(context, ref, overlayKey(o));
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(locked ? Icons.lock_outline : icon),
        title: Text(o.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(locked ? '$subtitle · ${tr('locked')}' : subtitle),
        onTap: () async {
          if (!await may() || !context.mounted) return;
          o.onMap ? showOnMap(ref, o) : PdfReaderScreen.open(context, o.pdfPath, o.name);
        },
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            if ((v == 'map' || v == 'read') && (!await may() || !context.mounted)) return;
            if (v == 'map') showOnMap(ref, o);
            if (v == 'read') PdfReaderScreen.open(context, o.pdfPath, o.name);
            if (v == 'notes') _showNotes(context, o);
            if (v == 'remove') await _remove(context, ref, o);
          },
          itemBuilder: (_) => [
            if (o.onMap) PopupMenuItem(value: 'map', child: Text(tr('Show on map'))),
            if (o.kind != OverlayKind.vector) PopupMenuItem(value: 'read', child: Text(tr('Read document'))),
            if (o.notes.isNotEmpty) PopupMenuItem(value: 'notes', child: Text(tr('Import notes'))),
            PopupMenuItem(value: 'remove', child: Text(tr('Remove from device'))),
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
  ref.read(currentTabProvider.notifier).state = kTabMap;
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
      title: Text(tr('Remove from device?')),
      content: Text('"${o.name}" will be removed from WanoMaps. The original file is not affected.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Remove'))),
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
  return openPath(context, ref, path);
}

/// Open a file already on the phone (picked, or a Discover map copied out of the app).
Future<void> openPath(BuildContext context, WidgetRef ref, String path) async {
  final ext = path.toLowerCase().split('.').last;
  if ((ext == 'wmp' || ext == 'pdf') && !await mayAddLimitedFile(context, ref)) return;
  if (!context.mounted) return;
  if (ext == 'wmp') return importFromDevice(context, ref, path);
  if (ext == 'mbtiles') return _importBasemap(context, ref, path);
  if (!kOpenableExtensions.contains(ext)) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Supported: .wmp projects, PDF, KML, KMZ, GPX, GeoJSON, raster MBTiles (offline basemap). '
            'Aerial photos (ECW, GeoTIFF…) go into a project with WanoMaps Builder.'))));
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
        title: Text(tr('Cannot open file')),
        content: Text(error ?? 'Unknown error'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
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
    builder: (_) => AlertDialog(content: Row(children: [
      CircularProgressIndicator(),
      SizedBox(width: 16),
      Expanded(child: Text(tr('Copying the offline basemap…'))),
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
        title: Text(tr('Cannot use this MBTiles file')),
        content: Text(error!),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
      ),
    );
    return;
  }
  ref.invalidate(offlineBasemapsProvider);
  ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: id));
  ref.read(currentTabProvider.notifier).state = kTabMap;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Offline basemap added and selected'))));
}

class _OfflineBasemapsSection extends ConsumerWidget {
  const _OfflineBasemapsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(offlineBasemapsProvider).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(tr('Offline basemaps')),
      for (final b in list)
        Panel(children: [ListTile(
            leading: const Icon(Icons.download_done),
            title: Text(b.name),
            subtitle: Text('Raster MBTiles · zoom ${b.minZoom}–${b.maxZoom}'),
            onTap: () {
              ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: 'offline-${b.id}'));
              ref.read(currentTabProvider.notifier).state = kTabMap;
            },
            trailing: IconButton(
              tooltip: tr('Remove'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: Text('Remove "${b.name}"?'),
                    content: Text(tr('The copy on this phone is deleted. The original file is not touched.')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Remove'))),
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
          )]),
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
    final locked = ref.watch(lockedFilesProvider).contains(projectKey(s));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          if (await mayOpenFile(context, ref, projectKey(s))) openProject(ref, s);
        },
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
                Row(children: [
                  if (locked) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.lock_outline, size: 18, color: scheme.primary)),
                  Expanded(child: Text(s.name, style: Theme.of(context).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis)),
                ]),
                const SizedBox(height: 4),
                Text('${trf('{n} layers', {'n': s.layers})} · ${trf('{n} features', {'n': s.features})} · ${humanBytes(s.packageSize)}',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: Space.xs),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (s.lastOpened != null) Tag(trf('Opened {ago}', {'ago': agoText(s.lastOpened!)})),
                  if (s.documents > 0) Tag('${s.documents} docs'),
                  if (s.tilesets > 0) Tag(tr('Offline tiles'), icon: Icons.download_done),
                  if (s.problems > 0)
                    InkWell(
                      onTap: () => showReport(context, s.name, s.report),
                      child: Tag(trf('{n} import notes', {'n': s.problems}), icon: Icons.info_outline, color: WanoColors.of(context).info),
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
              itemBuilder: (_) => [
                PopupMenuItem(value: 'info', child: Text(tr('Project info'))),
                PopupMenuItem(value: 'report', child: Text(tr('Import report'))),
                PopupMenuItem(value: 'remove', child: Text(tr('Remove from device'))),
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
  ref.read(currentTabProvider.notifier).state = kTabMap; // Maps
}

Future<void> importFromDevice(BuildContext context, WidgetRef ref, String path) async {
  final library = await ref.read(libraryProvider.future);
  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(content: Row(children: [
      CircularProgressIndicator(),
      SizedBox(width: 16),
      Expanded(child: Text(tr('Checking and unpacking the project…'))),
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
      title: Text(tr('Remove project?')),
      content: Text('"${s.name}" will be removed from this device. The original .wmp file is not affected.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Remove'))),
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
            subtitle: Text(tr('Every component of the package and what happened to it'))),
        for (final i in items)
          ListTile(leading: Icon(icon(i.status), color: color(i.status)), title: Text(i.component), subtitle: Text(i.message)),
      ]),
    ),
  );
}
