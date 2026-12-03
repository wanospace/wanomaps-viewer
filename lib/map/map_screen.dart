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
import '../app/settings.dart';
import '../overlays/overlay_store.dart';
import '../projects/import_service.dart';
import '../projects/project_library.dart';
import '../wmp/style_translator.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import 'basemaps.dart';
import 'feature_sheet.dart';
import 'layer_panel.dart';
import 'style_builder.dart';

/// Per-session layer visibility overrides: wmp layer uid → visible.
final visibilityProvider = StateProvider<Map<String, bool>>((ref) => {});

class MapScreen extends ConsumerWidget {
  const MapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(openProjectProvider);
    final glyphs = ref.watch(glyphsProvider).value;
    final overlays = ref.watch(overlaysProvider).value ?? const <OverlayItem>[];
    final settings = ref.watch(settingsProvider);
    if (glyphs == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    // The map is only re-created when its content changes (project, imported files, basemap keys) —
    // switching basemap or toggling layers is done on the live map.
    final key = [
      project?.uid ?? '-',
      for (final o in overlays) o.id,
      settings.esriKey.hashCode,
      settings.customUrl.hashCode,
    ].join('|');
    return _MapView(key: ValueKey(key), project: project, overlays: overlays, glyphs: glyphs);
  }
}

/// Projects whose styling notes were already announced this session.
final _notesShown = <String>{};

class _MapView extends ConsumerStatefulWidget {
  const _MapView({super.key, required this.project, required this.overlays, required this.glyphs});
  final ProjectSummary? project;
  final List<OverlayItem> overlays;
  final String glyphs;

  @override
  ConsumerState<_MapView> createState() => _MapViewState();
}

class _MapViewState extends ConsumerState<_MapView> {
  WmpManifest? manifest;
  Map<String, dynamic> styles = const {};
  late final BuiltStyle built;
  late final String styleString;
  late final List<BasemapDef> basemaps;
  MapLibreMapController? controller;
  final coords = ValueNotifier<String>('');

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    if (project != null) {
      manifest = loadManifest(project.dir);
      styles = loadStyles(project.dir);
    }
    final settings = ref.read(settingsProvider);
    basemaps = basemapCatalogue(settings.basemapSettings);
    built = buildProjectStyle(
      projectDir: project?.dir,
      manifest: manifest,
      styles: styles,
      basemaps: basemaps,
      activeBasemap: settings.basemap,
      glyphs: widget.glyphs,
      overlays: widget.overlays,
      hiddenOverlays: ref.read(hiddenOverlaysProvider),
      visibilityOverrides: ref.read(visibilityProvider),
    );
    styleString = jsonEncode(built.style); // encoded once, not on every rebuild
  }

  @override
  void dispose() {
    coords.dispose();
    super.dispose();
  }

  LatLngBounds? get _bounds {
    BBox? e = manifest?.defaultExtent;
    if (e == null) {
      for (final o in widget.overlays.where((o) => o.onMap && !ref.read(hiddenOverlaysProvider).contains(o.id))) {
        final b = o.bbox;
        if (b == null) continue;
        e = e == null
            ? b
            : BBox(math.min(e.west, b.west), math.min(e.south, b.south), math.max(e.east, b.east), math.max(e.north, b.north));
      }
    }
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
    if (!_focusPending()) _fit();
    // once per project per session: the map is rebuilt whenever data is added or the basemap key changes
    if (built.notes.isNotEmpty && mounted && _notesShown.add(widget.project?.uid ?? '')) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        // Snackbars with an action persist by default; this one must not cover the map controls.
        persist: false,
        duration: const Duration(seconds: 5),
        content: Text('${built.notes.length} styling note(s)'),
        action: SnackBarAction(label: 'Show', onPressed: _showNotes),
      ));
    }
  }

  /// Zoom to a pending focus request (a file just opened), else to the project / data.
  bool _focusPending() {
    final req = ref.read(focusBoundsProvider);
    if (req == null || !widget.overlays.any((o) => o.id == req.id)) return false;
    ref.read(focusBoundsProvider.notifier).state = null;
    final f = req.bounds;
    // Jump (no animation): the request often arrives while the map tab is still hidden, and an
    // animation started off-screen can be dropped by the platform view.
    _fitBounds(LatLngBounds(southwest: LatLng(f[1], f[0]), northeast: LatLng(f[3], f[2])), animate: false);
    return true;
  }

  void _fit() {
    final b = _bounds;
    if (b != null) _fitBounds(b);
  }

  void _fitBounds(LatLngBounds? b, {bool animate = true}) {
    final c = controller;
    if (b == null || c == null) return;
    final update = (b.northeast.latitude - b.southwest.latitude).abs() < 1e-6
        ? CameraUpdate.newLatLngZoom(b.southwest, 15)
        : CameraUpdate.newLatLngBounds(b, left: 32, top: 96, right: 64, bottom: 32);
    animate ? c.animateCamera(update) : c.moveCamera(update);
  }

  Future<Uint8List?> _markerPng(MarkerImage img) async {
    if (img.iconAsset != null) {
      final f = File(p.joinAll([widget.project!.dir, ...img.iconAsset!.split('/')]));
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
    final overlayHits = <Map>[];
    for (final h in hits) {
      final props = (h is Map ? h['properties'] : null) as Map?;
      if (props == null) continue;
      final uid = props['wmp_layer'];
      final fid = props['wmp_fid'];
      if (uid is String && fid is num && !picks.any((x) => x.layerUid == uid && x.fid == fid.toInt())) {
        picks.add((layerUid: uid, fid: fid.toInt()));
      } else if (props['ovl_id'] != null &&
          !overlayHits.any((o) => o['ovl_id'] == props['ovl_id'] && o['ovl_fid'] == props['ovl_fid'])) {
        overlayHits.add(props);
      }
    }
    if (!mounted) return;
    if (overlayHits.isNotEmpty) {
      await _showOverlayFeatures(overlayHits);
    } else if (picks.isNotEmpty && widget.project != null && manifest != null) {
      await showFeatureSheet(context, projectDir: widget.project!.dir, manifest: manifest!, picks: picks);
    }
  }

  Future<void> _showOverlayFeatures(List<Map> hits) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.45,
          builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            for (final h in hits) ...[
              Text('${h['name'] ?? 'Feature'}', style: Theme.of(c).textTheme.titleLarge),
              Text(widget.overlays.where((o) => o.id == h['ovl_id']).firstOrNull?.name ?? '',
                  style: Theme.of(c).textTheme.bodySmall),
              const Divider(),
              for (final e in h.entries)
                if (!{'ovl_id', 'ovl_fid', 'name'}.contains(e.key) && e.value != null && '${e.value}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 120, child: Text('${e.key}', style: Theme.of(c).textTheme.bodySmall)),
                      Expanded(child: SelectableText('${e.value}')),
                    ]),
                  ),
              const SizedBox(height: 16),
            ],
          ]),
        ),
      );

  void _setVisible(String layerUid, bool visible) {
    ref.read(visibilityProvider.notifier).state = {...ref.read(visibilityProvider), layerUid: visible};
    for (final id in built.mapLayerIds[layerUid] ?? const <String>[]) {
      controller?.setLayerVisibility(id, visible);
    }
  }

  void _setOverlayVisible(String id, bool visible) {
    ref.read(hiddenOverlaysProvider.notifier).toggle(id, visible);
    for (final l in built.mapLayerIds[id] ?? const <String>[]) {
      controller?.setLayerVisibility(l, visible);
    }
  }

  void _showNotes() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Text('Styling notes', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final n in built.notes) ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text(n)),
        ]),
      );

  void _onCameraIdle() {
    final pos = controller?.cameraPosition;
    if (pos == null) return;
    final dms = ref.read(settingsProvider).coordFormat == 'dms';
    coords.value = '${formatCoord(pos.target.latitude, true, dms)}  ${formatCoord(pos.target.longitude, false, dms)}'
        ' · z${pos.zoom.toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(focusBoundsProvider, (_, next) {
      // after the tab switch has been laid out, so the camera fits the visible map
      if (next != null && controller != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusPending() : null);
    });
    final b = _bounds;
    final center = b == null
        ? const LatLng(-2.5, 118)
        : LatLng((b.southwest.latitude + b.northeast.latitude) / 2, (b.southwest.longitude + b.northeast.longitude) / 2);
    final scheme = Theme.of(context).colorScheme;
    final m = manifest;
    final title = m?.projectName ?? (widget.overlays.any((o) => o.onMap) ? 'My data' : 'WanoMaps');
    return Scaffold(
      body: Stack(children: [
        MapLibreMap(
          styleString: styleString,
          initialCameraPosition: CameraPosition(target: center, zoom: b == null ? 4 : 8),
          onMapCreated: (c) => controller = c,
          onStyleLoadedCallback: _onStyleLoaded,
          onMapClick: _onTap,
          compassEnabled: true,
          trackCameraPosition: true, // keeps controller.cameraPosition current (no widget rebuilds)
          onCameraIdle: _onCameraIdle,
          attributionButtonPosition: AttributionButtonPosition.bottomLeft,
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Material(
              elevation: 1,
              borderRadius: BorderRadius.circular(24),
              color: scheme.surface.withValues(alpha: 0.94),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => ref.read(currentTabProvider.notifier).state = 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    Icon(Icons.layers_outlined, size: 20, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                        ValueListenableBuilder<String>(
                          valueListenable: coords,
                          builder: (_, v, __) => Text(
                            v.isEmpty ? (m == null ? 'Open a project or file in Library' : '${m.layers.length} layers') : v,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 16,
          child: Column(children: [
            _MapButton(icon: Icons.layers, tooltip: 'Layers & legend', onPressed: _openLayers),
            _MapButton(icon: Icons.satellite_alt_outlined, tooltip: 'Basemap', onPressed: _chooseBasemap),
            _MapButton(icon: Icons.fit_screen, tooltip: 'Zoom to data', onPressed: _fit),
            _MapButton(icon: Icons.add, tooltip: 'Zoom in', onPressed: () => controller?.animateCamera(CameraUpdate.zoomIn())),
            _MapButton(icon: Icons.remove, tooltip: 'Zoom out', onPressed: () => controller?.animateCamera(CameraUpdate.zoomOut())),
          ]),
        ),
      ]),
    );
  }

  void _openLayers() {
    final m = manifest;
    final effective = m == null ? const <String, bool>{} : effectiveVisibility(m);
    showLayerPanel(
      context,
      manifest: m,
      styles: styles,
      visibleOf: (uid) => ref.read(visibilityProvider)[uid] ?? effective[uid] ?? true,
      onToggle: _setVisible,
      overlays: widget.overlays.where((o) => o.onMap).toList(),
      overlayVisible: (id) => !ref.read(hiddenOverlaysProvider).contains(id),
      onOverlayToggle: _setOverlayVisible,
    );
  }

  Future<void> _chooseBasemap() async {
    final current = ref.read(settingsProvider).basemap;
    final choice = await showModalBottomSheet<BasemapDef>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final b in basemaps)
            ListTile(
              leading: Icon(b.id == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: b.id == current ? Theme.of(c).colorScheme.primary : null),
              title: Text(b.name),
              subtitle: Text(b.subtitle),
              enabled: b.available,
              onTap: () => Navigator.pop(c, b),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == null || choice.id == current) return;
    for (final id in built.basemapLayerIds) {
      await controller?.setLayerVisibility(id, id == choice.layerId);
    }
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: choice.id));
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FloatingActionButton.small(
          heroTag: tooltip,
          tooltip: tooltip,
          elevation: 1,
          onPressed: onPressed,
          child: Icon(icon),
        ),
      );
}

/// Decimal degrees or degrees-minutes-seconds.
String formatCoord(double v, bool lat, bool dms) {
  if (!dms) return v.toStringAsFixed(5);
  final h = lat ? (v >= 0 ? 'N' : 'S') : (v >= 0 ? 'E' : 'W');
  var a = v.abs();
  final d = a.floor();
  a = (a - d) * 60;
  final mnt = a.floor();
  final sec = (a - mnt) * 60;
  return '$d°${mnt.toString().padLeft(2, '0')}′${sec.toStringAsFixed(1).padLeft(4, '0')}″$h';
}
