import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path/path.dart' as p;

import '../app/app.dart';
import '../projects/import_service.dart';
import '../projects/project_library.dart';
import '../wmp/style_translator.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import 'feature_sheet.dart';
import 'layer_panel.dart';
import 'style_builder.dart';

final basemapProvider = StateProvider<Basemap>((ref) => Basemap.osm);

/// Per-session layer visibility overrides: wmp layer uid → visible.
final visibilityProvider = StateProvider<Map<String, bool>>((ref) => {});

class MapScreen extends ConsumerWidget {
  const MapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(openProjectProvider);
    if (project == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Maps')),
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.map_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            const Text('No project open'),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => ref.read(currentTabProvider.notifier).state = 1,
              child: const Text('Choose a project'),
            ),
          ]),
        ),
      );
    }
    return _ProjectMap(key: ValueKey('${project.uid}-${ref.watch(basemapProvider).name}'), project: project);
  }
}

class _ProjectMap extends ConsumerStatefulWidget {
  const _ProjectMap({super.key, required this.project});
  final ProjectSummary project;

  @override
  ConsumerState<_ProjectMap> createState() => _ProjectMapState();
}

class _ProjectMapState extends ConsumerState<_ProjectMap> {
  late final WmpManifest manifest;
  late final Map<String, dynamic> styles;
  late final BuiltStyle built;
  MapLibreMapController? controller;
  String coords = '';

  @override
  void initState() {
    super.initState();
    manifest = loadManifest(widget.project.dir);
    styles = loadStyles(widget.project.dir);
    built = buildProjectStyle(
      projectDir: widget.project.dir,
      manifest: manifest,
      styles: styles,
      basemap: ref.read(basemapProvider),
      visibilityOverrides: ref.read(visibilityProvider),
    );
  }

  LatLngBounds? get _bounds {
    final e = manifest.defaultExtent;
    if (e == null) return null;
    return LatLngBounds(southwest: LatLng(e.south, e.west), northeast: LatLng(e.north, e.east));
  }

  Future<void> _onStyleLoaded() async {
    final c = controller;
    if (c == null) return;
    for (final img in built.images) {
      final bytes = await _markerPng(img);
      if (bytes != null) await c.addImage(img.id, bytes);
    }
    _fit();
    if (built.notes.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        // Snackbars with an action persist by default; this one must not cover the map controls.
        persist: false,
        duration: const Duration(seconds: 6),
        content: Text('${built.notes.length} styling note(s)'),
        action: SnackBarAction(label: 'Show', onPressed: () => _showNotes()),
      ));
    }
  }

  void _fit() {
    final b = _bounds;
    if (b != null) controller?.animateCamera(CameraUpdate.newLatLngBounds(b, left: 32, top: 96, right: 32, bottom: 32));
  }

  Future<Uint8List?> _markerPng(MarkerImage img) async {
    if (img.iconAsset != null) {
      final f = File(p.joinAll([widget.project.dir, ...img.iconAsset!.split('/')]));
      return f.existsSync() ? f.readAsBytesSync() : null;
    }
    final size = math.max(4.0, img.sizePx) * 2; // 2× for crisp rendering
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final fill = Paint()..color = Color(parseWmpColor(img.fill) ?? 0xFF3B82F6);
    final stroke = Paint()
      ..color = Color(parseWmpColor(img.stroke) ?? 0xFF000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = img.strokeWidth * 2;
    final path = _shapePath(img.shape ?? 'square', size);
    canvas.drawPath(path, fill);
    if (img.strokeWidth > 0) canvas.drawPath(path, stroke);
    final image = await recorder.endRecording().toImage(size.ceil(), size.ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Path _shapePath(String shape, double s) {
    final c = s / 2, r = s / 2 * 0.9;
    final path = Path();
    switch (shape) {
      case 'triangle':
        path.addPolygon([Offset(c, c - r), Offset(c + r, c + r), Offset(c - r, c + r)], true);
      case 'diamond':
        path.addPolygon([Offset(c, c - r), Offset(c + r, c), Offset(c, c + r), Offset(c - r, c)], true);
      case 'star':
        path.addPolygon([
          for (var i = 0; i < 10; i++)
            Offset(c + (i.isEven ? r : r * 0.45) * math.sin(i * math.pi / 5), c - (i.isEven ? r : r * 0.45) * math.cos(i * math.pi / 5))
        ], true);
      case 'cross':
        path
          ..addRect(Rect.fromCenter(center: Offset(c, c), width: 2 * r, height: r / 2))
          ..addRect(Rect.fromCenter(center: Offset(c, c), width: r / 2, height: 2 * r));
      case 'x':
        path.addPolygon([Offset(c - r, c - r * 0.7), Offset(c - r * 0.7, c - r), Offset(c + r, c + r * 0.7), Offset(c + r * 0.7, c + r)], true);
        path.addPolygon([Offset(c + r, c - r * 0.7), Offset(c + r * 0.7, c - r), Offset(c - r, c + r * 0.7), Offset(c - r * 0.7, c + r)], true);
      default:
        path.addRect(Rect.fromCenter(center: Offset(c, c), width: 2 * r, height: 2 * r));
    }
    return path;
  }

  Future<void> _onTap(math.Point<double> point, LatLng latLng) async {
    final c = controller;
    if (c == null || built.queryableLayerIds.isEmpty) return;
    final hits = await c.queryRenderedFeatures(point, built.queryableLayerIds, null);
    final picks = <({String layerUid, int fid})>[];
    for (final h in hits) {
      final props = (h is Map ? h['properties'] : null) as Map?;
      final uid = props?['wmp_layer'];
      final fid = props?['wmp_fid'];
      if (uid is String && fid is num && !picks.any((x) => x.layerUid == uid && x.fid == fid.toInt())) {
        picks.add((layerUid: uid, fid: fid.toInt()));
      }
    }
    if (picks.isEmpty || !mounted) return;
    await showFeatureSheet(context, projectDir: widget.project.dir, manifest: manifest, picks: picks);
  }

  void _setVisible(String layerUid, bool visible) {
    final map = {...ref.read(visibilityProvider), layerUid: visible};
    ref.read(visibilityProvider.notifier).state = map;
    for (final id in built.mapLayerIds[layerUid] ?? const <String>[]) {
      controller?.setLayerVisibility(id, visible);
    }
    setState(() {});
  }

  void _showNotes() => showModalBottomSheet<void>(
        context: context,
        builder: (_) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Text('Styling notes', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final n in built.notes) ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text(n)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final b = _bounds;
    final center = b == null
        ? const LatLng(-2.5, 118)
        : LatLng((b.southwest.latitude + b.northeast.latitude) / 2, (b.southwest.longitude + b.northeast.longitude) / 2);
    final effective = effectiveVisibility(manifest);
    final overrides = ref.watch(visibilityProvider);
    return Scaffold(
      body: Stack(children: [
        MapLibreMap(
          styleString: jsonEncode(built.style),
          initialCameraPosition: CameraPosition(target: center, zoom: 8),
          onMapCreated: (c) => controller = c,
          onStyleLoadedCallback: _onStyleLoaded,
          onMapClick: _onTap,
          compassEnabled: true,
          trackCameraPosition: true,
          onCameraIdle: () {
            final pos = controller?.cameraPosition;
            if (pos != null && mounted) {
              setState(() => coords = '${pos.target.latitude.toStringAsFixed(5)}, '
                  '${pos.target.longitude.toStringAsFixed(5)} · z${pos.zoom.toStringAsFixed(1)}');
            }
          },
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: Material(
                  elevation: 2,
                  borderRadius: BorderRadius.circular(28),
                  color: Theme.of(context).colorScheme.surface,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.layers_outlined),
                    title: Text(manifest.projectName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(coords.isEmpty ? '${manifest.layers.length} layers' : coords),
                    onTap: () => ref.read(currentTabProvider.notifier).state = 1,
                  ),
                ),
              ),
            ]),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 24,
          child: Column(children: [
            FloatingActionButton.small(
              heroTag: 'layers',
              tooltip: 'Layers & legend',
              onPressed: () => showLayerPanel(context,
                  manifest: manifest,
                  styles: styles,
                  visibleOf: (uid) => overrides[uid] ?? effective[uid] ?? true,
                  onToggle: _setVisible),
              child: const Icon(Icons.layers),
            ),
            const SizedBox(height: 8),
            FloatingActionButton.small(
              heroTag: 'basemap',
              tooltip: 'Basemap',
              onPressed: _chooseBasemap,
              child: const Icon(Icons.public),
            ),
            const SizedBox(height: 8),
            FloatingActionButton.small(heroTag: 'fit', tooltip: 'Zoom to project', onPressed: _fit, child: const Icon(Icons.fit_screen)),
            const SizedBox(height: 8),
            FloatingActionButton.small(
                heroTag: 'in', onPressed: () => controller?.animateCamera(CameraUpdate.zoomIn()), child: const Icon(Icons.add)),
            const SizedBox(height: 8),
            FloatingActionButton.small(
                heroTag: 'out', onPressed: () => controller?.animateCamera(CameraUpdate.zoomOut()), child: const Icon(Icons.remove)),
          ]),
        ),
      ]),
    );
  }

  Future<void> _chooseBasemap() async {
    final current = ref.read(basemapProvider);
    final choice = await showModalBottomSheet<Basemap>(
      context: context,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, children: [
        RadioListTile(
            value: Basemap.osm,
            groupValue: current,
            onChanged: (v) => Navigator.pop(c, v),
            title: const Text('OpenStreetMap'),
            subtitle: const Text('Online · © OpenStreetMap contributors')),
        RadioListTile(
            value: Basemap.none,
            groupValue: current,
            onChanged: (v) => Navigator.pop(c, v),
            title: const Text('None (offline)'),
            subtitle: const Text('Only the data inside the project')),
        const SizedBox(height: 16),
      ]),
    );
    if (choice != null && choice != current) ref.read(basemapProvider.notifier).state = choice;
  }
}
