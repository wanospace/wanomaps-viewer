import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../projects/project_library.dart';
import 'annotation.dart';
import 'track.dart';

/// `documents/wanomaps/userdata` — everything the user creates in the Viewer. Never inside a WMP.
final userDataRootProvider = FutureProvider<String>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return p.join(docs.path, 'wanomaps', 'userdata');
});

/// All markers and drawings, shown whichever project is open (one set since 0.19; older
/// per-project sets are merged in once, see [mergeProjectAnnotations]). New items remember the
/// project that was open in `project_uid`, for export.
class AnnotationsController extends Notifier<List<Annotation>> {
  AnnotationStore? _store;
  String? _dir;

  /// Folder for marker photos.
  String? get photoDir => _dir == null ? null : p.join(_dir!, 'photos');

  @override
  List<Annotation> build() {
    final root = ref.watch(userDataRootProvider).value;
    if (root == null) return const [];
    _dir = p.join(root, 'projects', 'global');
    _store = AnnotationStore(_dir!);
    return mergeProjectAnnotations(p.join(root, 'projects'), _dir!);
  }

  void _commit(List<Annotation> items) {
    state = items;
    _store?.save(items);
  }

  void upsert(Annotation a) {
    a.modified = DateTime.now();
    final project = ref.read(openProjectProvider)?.uid;
    if (project != null && !state.any((x) => x.id == a.id)) a.extra['project_uid'] ??= project;
    final i = state.indexWhere((x) => x.id == a.id);
    _commit(i < 0 ? [...state, a] : ([...state]..[i] = a));
  }

  void remove(String id) {
    final gone = state.where((a) => a.id == id).firstOrNull;
    _commit(state.where((a) => a.id != id).toList());
    for (final f in gone?.photos ?? const <String>[]) {
      deletePhotoFile(f);
    }
  }

  /// Removes the app's copy of a photo (a copy saved to the gallery stays there).
  void deletePhotoFile(String name) {
    final d = photoDir;
    if (d == null) return;
    try {
      File(p.join(d, name)).deleteSync();
    } on FileSystemException {
      // already gone
    }
  }

  Annotation? byId(String id) => state.where((a) => a.id == id).firstOrNull;
}

final annotationsProvider = NotifierProvider<AnnotationsController, List<Annotation>>(AnnotationsController.new);

final trackStoreProvider = FutureProvider<TrackStore>((ref) async => TrackStore(p.join(await ref.watch(userDataRootProvider.future), 'tracks')));

/// Saved tracks; bump [tracksVersionProvider] after changes.
final tracksVersionProvider = NotifierProvider<_Counter, int>(_Counter.new);

class _Counter extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final tracksProvider = FutureProvider<List<Track>>((ref) async {
  ref.watch(tracksVersionProvider);
  return (await ref.watch(trackStoreProvider.future)).list();
});

/// Track ids shown on the map.
final visibleTracksProvider = NotifierProvider<_IdSet, Set<String>>(_IdSet.new);

class _IdSet extends Notifier<Set<String>> {
  @override
  Set<String> build() => {};
  void set(String id, bool on) => state = on ? {...state, id} : ({...state}..remove(id));
}
