/// "Hotspots near my blocks": which project polygon layers count as blocks, the distance zone, and
/// the live report for the current fire detections. Settings are stored per project.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../projects/import_service.dart' show loadManifest;
import '../projects/project_library.dart';
import '../wmp/gpkg_reader.dart';
import '../wmp/wmp_manifest.dart';
import 'dataset.dart' show FetchStatus;
import 'intel_controller.dart';
import 'proximity.dart';

class BlockLayerConfig {
  const BlockLayerConfig(this.nameField, this.groupField);
  final String nameField;
  final String? groupField;

  Map<String, Object?> toJson() => {'name': nameField, 'group': groupField};
  static BlockLayerConfig fromJson(Map j) => BlockLayerConfig('${j['name']}', j['group'] as String?);
}

/// A polygon layer of the open project that can serve as blocks.
class BlockLayerCandidate {
  const BlockLayerCandidate(this.layer, this.textFields);
  final WmpLayer layer;
  final List<String> textFields; // string and integer fields usable as names
}

const kProximityDistances = [0.5, 1.0, 2.0, 5.0]; // km

class ProximityState {
  const ProximityState({
    this.projectUid,
    this.candidates = const [],
    this.layers = const {},
    this.bufferKm = 2,
    this.areas = const [],
    this.loading = false,
    this.error = '',
    this.report,
  });

  final String? projectUid;
  final List<BlockLayerCandidate> candidates;
  final Map<String, BlockLayerConfig> layers; // layer uid → fields; empty = off
  final double bufferKm;
  final List<AreaFeature> areas;
  final bool loading;
  final String error;
  final ProximityReport? report; // null while there is nothing to compare

  bool get enabled => layers.isNotEmpty;

  ProximityState copyWith({
    String? projectUid,
    List<BlockLayerCandidate>? candidates,
    Map<String, BlockLayerConfig>? layers,
    double? bufferKm,
    List<AreaFeature>? areas,
    bool? loading,
    String? error,
    ProximityReport? report,
    bool clearReport = false,
  }) =>
      ProximityState(
        projectUid: projectUid ?? this.projectUid,
        candidates: candidates ?? this.candidates,
        layers: layers ?? this.layers,
        bufferKm: bufferKm ?? this.bufferKm,
        areas: areas ?? this.areas,
        loading: loading ?? this.loading,
        error: error ?? this.error,
        report: clearReport ? null : (report ?? this.report),
      );
}

class ProximityController extends Notifier<ProximityState> {
  File? _file;
  Map<String, dynamic> _saved = {};
  int _gen = 0;
  String? _projectDir;

  @override
  ProximityState build() {
    ref.listen(openProjectProvider, (_, s) => _openProject(s), fireImmediately: false);
    ref.listen(intelProvider.select((s) => (s.active.contains('firms'), s.resultOf('firms').status, s.resultOf('firms').features)),
        (_, _) => _recompute());
    Future.microtask(() async {
      final dir = await getApplicationSupportDirectory();
      _file = File(p.join(dir.path, 'proximity.json'));
      if (_file!.existsSync()) {
        try {
          _saved = jsonDecode(_file!.readAsStringSync()) as Map<String, dynamic>;
        } on FormatException {
          _saved = {};
        }
      }
      _openProject(ref.read(openProjectProvider));
    });
    return const ProximityState();
  }

  void _openProject(ProjectSummary? project) {
    _gen++;
    _projectDir = project?.dir;
    if (project == null) {
      state = const ProximityState();
      return;
    }
    final WmpManifest m;
    try {
      m = loadManifest(project.dir);
    } on Object {
      state = ProximityState(projectUid: project.uid);
      return;
    }
    final candidates = [
      for (final l in m.layers)
        if (l.isVector && l.geometryType == 'polygon' && l.table != null)
          BlockLayerCandidate(l, [for (final f in l.fields) if (f.type == 'string' || f.type == 'integer') f.name]),
    ];
    final saved = _saved[project.uid] as Map?;
    Map<String, BlockLayerConfig> layers;
    double buffer;
    if (saved != null) {
      layers = {
        for (final e in ((saved['layers'] as Map?) ?? const {}).entries)
          if (candidates.any((c) => c.layer.uid == e.key)) '${e.key}': BlockLayerConfig.fromJson(e.value as Map),
      };
      buffer = (saved['buffer_km'] as num?)?.toDouble() ?? 2;
    } else {
      // first time: every polygon layer with an obvious block-name field
      layers = {};
      for (final c in candidates) {
        final name = guessField(c.textFields, kBlockNameFields.take(5).toList());
        if (name != null) layers[c.layer.uid] = BlockLayerConfig(name, guessField(c.textFields, kBlockGroupFields));
      }
      buffer = 2;
    }
    state = ProximityState(projectUid: project.uid, candidates: candidates, layers: layers, bufferKm: buffer);
    _loadAreas();
  }

  void _save() {
    final uid = state.projectUid;
    if (uid == null) return;
    _saved[uid] = {
      'buffer_km': state.bufferKm,
      'layers': {for (final e in state.layers.entries) e.key: e.value.toJson()},
    };
    _file?.writeAsStringSync(jsonEncode(_saved));
  }

  Future<void> _loadAreas() async {
    final dir = _projectDir;
    final gen = ++_gen;
    if (dir == null || state.layers.isEmpty) {
      state = state.copyWith(areas: const [], loading: false, error: '', clearReport: true);
      return;
    }
    state = state.copyWith(loading: true, error: '');
    final gpkg = p.join(dir, 'data', 'vectors.gpkg');
    final jobs = [
      for (final c in state.candidates)
        if (state.layers[c.layer.uid] case final cfg?) (c.layer, cfg.nameField, cfg.groupField),
    ];
    try {
      final areas = await Isolate.run(() {
        final r = GpkgReader(gpkg);
        try {
          return [
            for (final (layer, name, group) in jobs)
              ...loadBlockAreas(r, layer, p.join(dir, 'display', '${layer.uid}.geojson'), nameField: name, groupField: group),
          ];
        } finally {
          r.close();
        }
      });
      if (gen != _gen) return;
      state = state.copyWith(areas: areas, loading: false);
      _recompute();
    } on Object catch (e) {
      if (gen != _gen) return;
      state = state.copyWith(areas: const [], loading: false, error: 'Blocks could not be read: $e', clearReport: true);
    }
  }

  void _recompute() {
    final intel = ref.read(intelProvider);
    final firms = intel.resultOf('firms');
    // only compare against data that was actually received: while the first download runs or after
    // a failure there is no report, so "no detection near your blocks" is never shown for missing data
    final known = firms.status == FetchStatus.ok ||
        firms.status == FetchStatus.empty ||
        (firms.status == FetchStatus.loading && firms.fetchedAt != null);
    if (!intel.active.contains('firms') || state.areas.isEmpty || !known) {
      state = state.copyWith(clearReport: true);
      return;
    }
    state = state.copyWith(report: computeProximity(firms.features, state.areas, state.bufferKm * 1000));
  }

  void setLayer(String uid, bool on) {
    final c = state.candidates.where((c) => c.layer.uid == uid).firstOrNull;
    if (c == null) return;
    final layers = {...state.layers};
    if (on) {
      layers[uid] = BlockLayerConfig(
        guessField(c.textFields, kBlockNameFields) ?? (c.textFields.isEmpty ? 'wmp_fid' : c.textFields.first),
        guessField(c.textFields, kBlockGroupFields),
      );
    } else {
      layers.remove(uid);
    }
    state = state.copyWith(layers: layers);
    _save();
    _loadAreas();
  }

  void setFields(String uid, {required String nameField, String? groupField}) {
    if (!state.layers.containsKey(uid)) return;
    state = state.copyWith(layers: {...state.layers, uid: BlockLayerConfig(nameField, groupField)});
    _save();
    _loadAreas();
  }

  void setBuffer(double km) {
    state = state.copyWith(bufferKm: km);
    _save();
    _recompute();
  }

  /// Nearest block to a detection within the distance zone (for the detection sheet).
  ({AreaFeature area, double metres})? nearest(double lon, double lat) =>
      state.areas.isEmpty ? null : nearestArea(lon, lat, state.areas, state.bufferKm * 1000);
}

final proximityProvider = NotifierProvider<ProximityController, ProximityState>(ProximityController.new);
