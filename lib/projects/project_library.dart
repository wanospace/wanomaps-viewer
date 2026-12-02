import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'import_service.dart';

class ProjectSummary {
  ProjectSummary(this.dir, this.json);
  final String dir;
  final Map<String, dynamic> json;

  String get uid => '${json['uid']}';
  String get name => '${json['name']}';
  String get description => '${json['description'] ?? ''}';
  String get author => '${json['author'] ?? ''}';
  int get layers => (json['layers'] as num?)?.toInt() ?? 0;
  int get features => (json['features'] as num?)?.toInt() ?? 0;
  int get documents => (json['documents'] as num?)?.toInt() ?? 0;
  int get tilesets => (json['tilesets'] as num?)?.toInt() ?? 0;
  int get packageSize => (json['package_size'] as num?)?.toInt() ?? 0;
  String get sourceCrs => '${json['source_crs'] ?? ''}';
  String get sourceFile => '${json['source_file'] ?? ''}';
  DateTime? get importedAt => DateTime.tryParse('${json['imported_at']}');
  DateTime? get lastOpened => json['last_opened'] == null ? null : DateTime.tryParse('${json['last_opened']}');
  String? get thumbnailFile {
    final t = json['thumbnail'];
    if (t is! String) return null;
    final f = p.joinAll([dir, ...t.split('/')]);
    return File(f).existsSync() ? f : null;
  }

  List<ImportItem> get report => [for (final i in (json['report'] as List? ?? const [])) ImportItem.fromJson(i as Map)];
  int get problems => report.where((i) => i.status != ImportStatus.loaded).length;
}

class ProjectLibrary {
  ProjectLibrary(this.root);
  final String root;

  List<ProjectSummary> list() {
    final dir = Directory(root);
    if (!dir.existsSync()) return [];
    final out = <ProjectSummary>[];
    for (final d in dir.listSync().whereType<Directory>()) {
      final f = File(p.join(d.path, 'project.json'));
      if (d.path.endsWith('.importing') || !f.existsSync()) continue;
      try {
        out.add(ProjectSummary(d.path, jsonDecode(f.readAsStringSync()) as Map<String, dynamic>));
      } on FormatException {
        // damaged summary: ignore entry (re-import fixes it)
      }
    }
    out.sort((a, b) => (b.lastOpened ?? b.importedAt ?? DateTime(0)).compareTo(a.lastOpened ?? a.importedAt ?? DateTime(0)));
    return out;
  }

  void touch(ProjectSummary s) {
    s.json['last_opened'] = DateTime.now().toUtc().toIso8601String();
    File(p.join(s.dir, 'project.json')).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(s.json));
  }

  void remove(ProjectSummary s) => Directory(s.dir).deleteSync(recursive: true);
}

final libraryProvider = FutureProvider<ProjectLibrary>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  final root = p.join(docs.path, 'wanomaps', 'projects');
  Directory(root).createSync(recursive: true);
  return ProjectLibrary(root);
});

final projectsProvider = FutureProvider<List<ProjectSummary>>((ref) async {
  final lib = await ref.watch(libraryProvider.future);
  return lib.list();
});

/// The project currently shown on the map (null = none).
final openProjectProvider = StateProvider<ProjectSummary?>((ref) => null);
