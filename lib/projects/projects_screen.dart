import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app.dart';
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

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Projects')),
      floatingActionButton: FloatingActionButton.extended(
        shape: const StadiumBorder(),
        onPressed: () => importFromDevice(context, ref),
        icon: const Icon(Icons.file_open_outlined),
        label: const Text('Open .wmp'),
      ),
      body: projects.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Library error: $e')),
        data: (list) => list.isEmpty
            ? const _EmptyLibrary()
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _ProjectCard(list[i]),
              ),
      ),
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
          Text('No projects yet', style: t.titleLarge),
          const SizedBox(height: 8),
          Text('Open a .wmp file exported from WanoMaps Builder. It is checked, unpacked on this device '
              'and works offline.', textAlign: TextAlign.center, style: t.bodyMedium),
        ]),
      ),
    );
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

Future<void> importFromDevice(BuildContext context, WidgetRef ref) async {
  final picked = await FilePicker.pickFiles(type: FileType.any);
  final path = picked.isEmpty ? null : picked.single.path;
  if (path == null || !context.mounted) return;
  if (!path.toLowerCase().endsWith('.wmp')) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please choose a WanoMaps project file (.wmp).')));
    return;
  }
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
