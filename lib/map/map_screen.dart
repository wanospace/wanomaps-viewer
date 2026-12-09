import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:maplibre_gl/maplibre_gl.dart' hide Annotation;
import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../account/account.dart';
import '../account/account_screen.dart';
import '../account/limits.dart';
import '../app/app.dart';
import '../app/settings.dart';
import '../geo/geodesy.dart';
import '../gps/battery.dart';
import 'voice.dart';
import '../geo/utm.dart';
import '../gps/compass.dart';
import '../gps/location.dart';
import '../gps/recorder.dart';
import '../gps/smooth_position.dart';
import '../gps/tracking_sheet.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../intel/catalog.dart';
import '../intel/dataset.dart';
import '../intel/fire_style.dart';
import '../intel/intel_controller.dart';
import '../intel/intel_sheets.dart';
import '../intel/point_data_sheet.dart';
import '../intel/connectors/gov_maps.dart';
import '../intel/connectors/landcover.dart' show landCoverYear;
import '../intel/connectors/water.dart';
import '../online/online.dart';
import '../overlays/overlay_store.dart';
import '../print/print_content.dart';
import '../print/print_geometry.dart';
import '../print/print_pdf.dart';
import '../print/print_sheet.dart';
import '../print/print_style.dart';
import '../projects/import_service.dart';
import '../projects/project_library.dart';
import '../userdata/annotation.dart';
import '../userdata/annotation_sheets.dart';
import '../userdata/points_polygon_sheet.dart';
import '../userdata/mark_sources.dart';
import '../userdata/marker_photos.dart';
import '../userdata/providers.dart';
import '../userdata/export_ui.dart';
import '../userdata/track.dart';
import '../wmp/gpkg_reader.dart';
import '../wmp/style_translator.dart';
import '../wmp/wmp_color.dart';
import '../wmp/wmp_manifest.dart';
import 'basemaps.dart';
import 'feature_sheet.dart';
import 'layer_panel.dart';
import 'map_hud.dart';
import 'map_images.dart';
import 'map_target.dart';
import 'offline_basemaps.dart';
import 'route_panel.dart';
import 'search_sheet.dart';
import 'style_builder.dart';
import 'tools.dart';
import '../app/i18n.dart';

/// Per-session layer visibility overrides: wmp layer uid → visible.
final visibilityProvider = StateProvider<Map<String, bool>>((ref) => {});

/// Session switch for the user's markers & drawings layer.
final annotationsVisibleProvider = StateProvider<bool>((ref) => true);
final userLabelsVisibleProvider = StateProvider<bool>((ref) => true); // labels of my drawings and tracks

class MapScreen extends ConsumerWidget {
  const MapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // with member limits off everyone counts as a member here: nothing is switched off when signed out
    final member = !kMemberLimits || ref.watch(accountProvider).isMember;
    final locked = ref.watch(lockedFilesProvider);
    final open = ref.watch(openProjectProvider);
    final project = open != null && locked.contains(projectKey(open)) ? null : open;
    final glyphs = ref.watch(glyphsProvider).value;
    final overlays = inDrawingOrder([
      for (final o in ref.watch(overlaysProvider).value ?? const <OverlayItem>[])
        if (!locked.contains(overlayKey(o))) o,
    ]);
    final offline = ref.watch(offlineBasemapsProvider).value ?? const <OfflineBasemap>[];
    final settings = ref.watch(settingsProvider);
    final memberBasemap = kMemberBasemaps.contains(settings.basemap);
    if (!member && (memberBasemap || project != open || kMemberDatasets.any(ref.watch(intelProvider).active.contains))) {
      // signed out (or never signed in): switch member-only things off; files stay on the phone
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (project != open) ref.read(openProjectProvider.notifier).state = null;
        if (memberBasemap) ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: kDefaultBasemap));
        final intel = ref.read(intelProvider.notifier);
        for (final id in kMemberDatasets) {
          if (ref.read(intelProvider).active.contains(id)) intel.setActive(id, false);
        }
      });
    }
    if (glyphs == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    // The map is only re-created when its content changes (project, imported files, basemap
    // sources) — switching basemap, toggling layers and all user data are updated on the live map.
    final key = [
      project?.uid ?? '-',
      for (final o in overlays) o.id,
      for (final o in offline) o.id,
      settings.customUrl.hashCode,
      settings.labelSize,
      settings.onlineServices,
      settings.refBelow.join(','),
      memberBasemap && !member, // re-created once a guest's member basemap is switched off
    ].join('|');
    return _MapView(key: ValueKey(key), project: project, overlays: overlays, glyphs: glyphs, basemapSettings: settings.basemapSettingsWith(offline));
  }
}

/// Projects whose styling notes were already announced this session.
final _notesShown = <String>{};

enum _Panel { toolbar, tool, route }

class _MapView extends ConsumerStatefulWidget {
  const _MapView({super.key, required this.project, required this.overlays, required this.glyphs, required this.basemapSettings});
  final ProjectSummary? project;
  final List<OverlayItem> overlays;
  final String glyphs;
  final BasemapSettings basemapSettings;

  @override
  ConsumerState<_MapView> createState() => _MapViewState();
}

class _MapViewState extends ConsumerState<_MapView> with SingleTickerProviderStateMixin {
  WmpManifest? manifest;
  Map<String, dynamic> styles = const {};
  late final BuiltStyle built;
  late final String styleString;
  late final List<BasemapDef> basemaps;
  MapLibreMapController? controller;
  bool _ready = false;

  final camera = ValueNotifier(const CameraState());
  final loading = ValueNotifier(true);
  final online = ValueNotifier<bool?>(null);
  final tool = ToolController();
  final route = RouteController();
  _Panel panel = _Panel.toolbar;
  bool follow = false;
  Timer? _onlineTimer;
  AppLifecycleListener? _life; // no online checks while the app is hidden (screen off, tracking)
  // While hidden (screen locked during a track or route) the map is not drawn: GPS updates are
  // kept here, only the newest per source, and handed over on return instead of one per fix.
  bool _hidden = false;
  final _pendingSources = <String, Map<String, Object?>>{};
  RouteResult? _shownRoute;
  bool _navHeld = false;
  int _onlineFails = 0;
  bool _zoomOnFix = false; // first fix after pressing My location zooms in
  final _images = <String>{};

  // GPS drawing: glides between fixes, arrow from the compass (or the GPS course when moving fast)
  final _smooth = SmoothPosition();
  late final Ticker _gpsTicker = createTicker(_onGpsTick);
  Duration _lastTick = Duration.zero;
  bool _gpsDrawing = false, _compassOn = false, _cameraBusy = false, _landscape = false;
  // heading up: the map turns with the phone (second tap on the compass button)
  bool _headingUp = false, _rotating = false;
  DateTime _lastTurn = DateTime(0);
  double _landscapeSign = 1;

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    if (project != null) {
      manifest = loadManifest(project.dir);
      styles = loadStyles(project.dir);
    }
    final settings = ref.read(settingsProvider);
    basemaps = basemapCatalogue(widget.basemapSettings);
    built = buildProjectStyle(
      projectDir: project?.dir,
      manifest: manifest,
      styles: styles,
      basemaps: basemaps,
      activeBasemap: _activeId(settings.basemap),
      glyphs: widget.glyphs,
      overlays: widget.overlays,
      hiddenOverlays: ref.read(hiddenOverlaysProvider),
      visibilityOverrides: ref.read(visibilityProvider),
      labelScale: settings.labelScale,
      opacity: ref.read(layerOpacityProvider),
      reference: settings.onlineServices,
      refOn: settings.refLayers,
      refBelow: settings.refBelow,
    );
    styleString = jsonEncode(built.style); // encoded once, not on every rebuild
    tool.addListener(_pushTool);
    route.addListener(_pushRoute);
    route.speaker = speak;
    _startOnlineChecks();
    _life = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        _onlineTimer?.cancel();
        // no sensor readings or map turns while nobody looks (they would pile up for the return)
        _syncCompass();
        if (_headingUp) ref.read(compassProvider.notifier).release();
      },
      onShow: _onShow,
    );
  }

  /// Back from the background (screen unlocked): hand the map only the latest of each source.
  void _onShow() {
    _hidden = false;
    if (_headingUp) ref.read(compassProvider.notifier).acquire();
    _syncCompass();
    final latest = Map.of(_pendingSources);
    _pendingSources.clear();
    latest.forEach(_setSource);
    _startOnlineChecks();
  }

  void _startOnlineChecks() {
    _onlineTimer?.cancel();
    _onlineTimer = Timer.periodic(const Duration(seconds: 30), (_) => _checkOnline());
    _checkOnline();
  }

  @override
  void dispose() {
    _gpsTicker.dispose();
    if (_compassOn) ref.read(compassProvider.notifier).release();
    if (_headingUp) ref.read(compassProvider.notifier).release();
    _onlineTimer?.cancel();
    _life?.dispose();
    _loadingTimer?.cancel();
    camera.dispose();
    loading.dispose();
    online.dispose();
    tool.dispose();
    if (_navHeld) ref.read(locationProvider.notifier).release('route');
    route.dispose();
    super.dispose();
  }

  /// The saved basemap, or the default when it is no longer offered (removed file or provider).
  String _activeId(String id) => basemaps.any((b) => b.id == id) ? id : kDefaultBasemap;

  BasemapDef? get _activeBasemap {
    final id = _activeId(ref.read(settingsProvider).basemap);
    return basemaps.where((b) => b.id == id).firstOrNull;
  }

  List<double> get _center => [camera.value.lon, camera.value.lat];

  /// Online indicator: HTTP HEAD to the active basemap's tile host (MapLibre reports no tile
  /// errors to Flutter). Offline basemaps / "None" need no network: no badge.
  Future<void> _checkOnline() async {
    final host = ref.read(settingsProvider).onlineServices ? _activeBasemap?.host : null;
    if (host == null) {
      online.value = null;
      return;
    }
    final ok = await hostReachable(host);
    _onlineFails = ok ? 0 : _onlineFails + 1;
    // one failed probe can be a hiccup: report offline after two in a row
    if (mounted) online.value = ok || _onlineFails < 2;
  }

  LatLngBounds? get _bounds {
    BBox? e = manifest?.defaultExtent;
    if (e == null) {
      for (final o in widget.overlays.where((o) => o.onMap && !ref.read(hiddenOverlaysProvider).contains(o.id))) {
        final b = o.bbox;
        if (b == null) continue;
        e = e == null ? b : BBox(math.min(e.west, b.west), math.min(e.south, b.south), math.max(e.east, b.east), math.max(e.north, b.north));
      }
    }
    if (e == null) return null;
    return LatLngBounds(southwest: LatLng(e.south, e.west), northeast: LatLng(e.north, e.east));
  }

  // ------------------------------------------------------------------ style & sources

  Future<void> _onStyleLoaded() async {
    final c = controller;
    if (c == null) return;
    final swap = _styleSwap; // the print style has loaded: nothing of ours to add to it
    if (swap != null) {
      _styleSwap = null;
      if (!swap.isCompleted) swap.complete();
      return;
    }
    for (final img in built.images) {
      final bytes = await _wmpMarkerPng(img);
      if (bytes != null) await c.addImage(img.id, bytes);
    }
    await c.addImage(kGpsArrowImage, await gpsArrowPng());
    _ready = true;
    await _pushAnnotations();
    await _pushTracks();
    await _pushLive();
    await _pushGps();
    await _pushTool();
    await _pushRoute(force: true);
    await _pushFire();
    await _pushRasters();
    if (!ref.read(annotationsVisibleProvider)) _setAnnotationsVisible(false);
    if (!ref.read(userLabelsVisibleProvider)) _setLabelsVisible(false);
    if (_restoringStyle) {
      // back from printing: the style as first loaded, so re-apply what was switched since
      _restoringStyle = false;
      _reapplyVisibility();
      return;
    }
    if (!_focusPending() && !_consumeTarget()) _fit();
    // once per project per session: the map is rebuilt whenever data is added or the basemap key changes
    if (built.notes.isNotEmpty && mounted && _notesShown.add(widget.project?.uid ?? '')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 5),
          content: Text('${built.notes.length} styling note(s)'),
          action: SnackBarAction(label: tr('Show'), onPressed: _showNotes),
        ),
      );
    }
  }

  Future<void> _setSource(String id, Map<String, Object?> fc) async {
    if (!_ready || controller == null) return;
    if (_hidden) {
      _pendingSources[id] = fc;
      return;
    }
    try {
      await controller!.setGeoJsonSource(id, fc);
    } catch (_) {
      // map disposed while updating
    }
  }

  Future<void> _pushAnnotations() async {
    final items = ref.read(annotationsProvider);
    final c = controller;
    if (!_ready || c == null) return;
    for (final a in items.where((a) => a.geometryType == 'Point')) {
      final id = markerImageId(a.symbol, a.color);
      if (_images.add(id)) await c.addImage(id, await userMarkerPng(a.symbol, a.color));
    }
    await _setSource(UserSource.annotations, featureCollection(items.map((a) => a.toFeature())));
  }

  Future<void> _pushTracks() async {
    final visible = ref.read(visibleTracksProvider);
    final tracks = ref.read(tracksProvider).value ?? const <Track>[];
    final f = <Map<String, Object?>>[];
    for (final t in tracks.where((t) => visible.contains(t.id))) {
      final feat = t.toFeature();
      if (feat != null) f.add(feat);
    }
    await _setSource(UserSource.tracks, featureCollection(f));
  }

  Future<void> _pushLive() async {
    final r = ref.read(recorderProvider);
    final feat = r.track?.toFeature(r.points);
    await _setSource(UserSource.live, featureCollection([?feat]));
  }

  Future<void> _pushGps() async {
    final g = ref.read(locationProvider);
    final pos = g.position;
    _syncCompass();
    if (pos == null || g.status == GpsStatus.off) {
      _smooth.clear();
      _gpsTicker.stop();
      await _setSource(UserSource.gps, featureCollection(const []));
      return;
    }
    final lat = pos.latitude, lon = pos.longitude;
    _smooth.setFix(lon, lat, pos.accuracy, DateTime.now());
    _updateHeading();
    if (follow && controller != null && _zoomOnFix && camera.value.zoom < 15) {
      _zoomOnFix = false;
      _cameraBusy = true;
      controller!
          .animateCamera(CameraUpdate.newLatLngZoom(LatLng(lat, lon), 16), duration: const Duration(milliseconds: 400))
          .whenComplete(() => _cameraBusy = false);
    }
    _zoomOnFix = false;
    _kickGps();
  }

  /// The compass runs while GPS is on and the map can be seen (not with the screen locked).
  void _syncCompass() {
    final g = ref.read(locationProvider);
    final on = !_hidden && (g.status == GpsStatus.active || g.status == GpsStatus.starting);
    if (on == _compassOn) return;
    _compassOn = on;
    on ? ref.read(compassProvider.notifier).acquire() : ref.read(compassProvider.notifier).release();
  }

  /// Compass button: north up → heading up → north up.
  Future<void> _compassPressed() async {
    final c = controller;
    if (c == null) return;
    if (_headingUp) {
      setState(() => _headingUp = false);
      ref.read(compassProvider.notifier).release();
      await c.animateCamera(CameraUpdate.bearingTo(0));
      return;
    }
    if (camera.value.bearing.abs() >= 0.5) {
      await c.animateCamera(CameraUpdate.bearingTo(0));
      await c.animateCamera(CameraUpdate.tiltTo(0));
      return;
    }
    setState(() => _headingUp = true);
    ref.read(compassProvider.notifier).acquire();
    _turnWithPhone();
    // a phone without a magnetometer never gives a reading: say so instead of doing nothing
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (!mounted || !_headingUp || ref.read(compassProvider) != null) return;
      setState(() => _headingUp = false);
      ref.read(compassProvider.notifier).release();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(persist: false, content: Text(tr('This phone gives no compass reading.'))));
    });
  }

  /// Heading up: turn the map to where the phone points (GPS course when moving fast).
  Future<void> _turnWithPhone() async {
    final c = controller;
    final h = _heading();
    if (!_headingUp || c == null || h == null || _rotating) return;
    final now = DateTime.now();
    if (now.difference(_lastTurn) < const Duration(milliseconds: 60)) return; // ~15 turns a second at most
    if (angleDelta(camera.value.bearing, h).abs() < 1.5) return; // ignore sensor jitter
    _rotating = true;
    _lastTurn = now;
    try {
      await c.moveCamera(CameraUpdate.bearingTo(h));
    } finally {
      _rotating = false;
    }
  }

  /// GPS course when moving fast enough for it to mean something, otherwise the compass.
  void _updateHeading() => _smooth.targetHeading = _heading();

  double? _heading() {
    final p = ref.read(locationProvider).position;
    double? h;
    if (p != null && p.heading >= 0 && p.speed >= 1.5) {
      h = p.heading;
    } else if (ref.read(compassProvider) case final c?) {
      h = c.heading;
      if (_landscape) {
        if (c.gravityX.abs() > 3) _landscapeSign = c.gravityX >= 0 ? 1 : -1; // remembered while lying flat
        h = (h + 90 * _landscapeSign + 360) % 360;
      }
    }
    return h;
  }

  void _kickGps() {
    if (!_gpsTicker.isActive) {
      _lastTick = Duration.zero;
      _gpsTicker.start();
    }
    if (_smooth.step(DateTime.now())) _drawGps();
  }

  void _onGpsTick(Duration elapsed) {
    if (elapsed - _lastTick < const Duration(milliseconds: 33)) return; // ~30 frames a second is smooth enough
    _lastTick = elapsed;
    final moved = _smooth.step(DateTime.now());
    if (moved) _drawGps();
    if (!_smooth.animating) _gpsTicker.stop();
  }

  Future<void> _drawGps() async {
    if (_gpsDrawing || !_smooth.hasPosition) return; // previous frame still being handed to the map
    _gpsDrawing = true;
    final lon = _smooth.lon!, lat = _smooth.lat!, r = _smooth.accuracy ?? 0, h = _smooth.heading;
    final ring = [
      for (var i = 0; i <= 48; i++)
        [lon + r / (111320 * math.cos(lat * math.pi / 180)) * math.cos(i * math.pi / 24), lat + r / 110540 * math.sin(i * math.pi / 24)],
    ];
    // while recording, a short line joins the last recorded point to the moving dot
    final rec = ref.read(recorderProvider);
    final last = rec.status == RecStatus.recording && rec.points.isNotEmpty ? rec.points.last : null;
    try {
      await _setSource(
        UserSource.gps,
        featureCollection([
          if (last != null)
            {
              'type': 'Feature',
              'properties': {},
              'geometry': {
                'type': 'LineString',
                'coordinates': [
                  [last.lon, last.lat],
                  [lon, lat],
                ],
              },
            },
          if (r > 0)
            {
              'type': 'Feature',
              'properties': {},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [ring],
              },
            },
          {
            'type': 'Feature',
            'properties': {'heading': ?h},
            'geometry': {
              'type': 'Point',
              'coordinates': [lon, lat],
            },
          },
        ]),
      );
      if (follow && !_cameraBusy && !_hidden && controller != null) await controller!.moveCamera(CameraUpdate.newLatLng(LatLng(lat, lon)));
    } finally {
      _gpsDrawing = false;
    }
  }

  Future<void> _pushTool() async {
    await _setSource(UserSource.tool, tool.toolFeatures());
    await _setSource(UserSource.toolVertices, tool.vertexFeatures());
    if (mounted) setState(() {});
  }

  Future<void> _pushFire() async {
    final s = ref.read(intelProvider);
    final on = s.active.contains('firms');
    final r = s.resultOf('firms');
    await _setSource(kFireSource, featureCollection(on ? fireMapFeatures(r, DateTime.now().toUtc(), s.opacityOf('firms')) : const []));
  }

  /// Raster intelligence layers (land cover, rain): added, replaced or removed on the live map.
  final _rasterUrl = <String, String>{};
  final _rasterOpacity = <String, double>{};
  final _rasterBelow = <String, bool>{}; // drawn below the user's maps (see kBelowMapsAnchor)
  bool _rasterBusy = false, _rasterAgain = false;

  /// The style layer right above the "below my maps" anchor: data layers put below the user's maps
  /// are added below it.
  String _firstAboveAnchor() {
    final ids = [for (final l in built.style['layers'] as List) (l as Map)['id'] as String];
    final i = ids.indexOf(kBelowMapsAnchor);
    return i >= 0 && i + 1 < ids.length ? ids[i + 1] : 'u-fire-heat';
  }

  Future<void> _pushRasters() async {
    final c = controller;
    if (!_ready || c == null) return;
    if (_rasterBusy) {
      _rasterAgain = true; // one pass at a time; the newest state wins
      return;
    }
    _rasterBusy = true;
    try {
      do {
        _rasterAgain = false;
        final s = ref.read(intelProvider);
        // top → bottom, so each layer can be put below the one above it
        for (final (id, maxZoom, attribution) in rasterOverlays.reversed) {
          final r = s.resultOf(id);
          final pic = r.image, g = r.grid;
          // tile layers are keyed by their URL, one-picture layers by the picture and its extent
          final want = !s.active.contains(id)
              ? null
              : r.tiles ?? (pic != null && g != null ? 'img:${identityHashCode(pic)}:${g.west},${g.north}' : null);
          final layer = 'intel-$id', source = 'intel-$id-src';
          final opacity = s.opacityOf(id);
          final belowMaps = rasterBelowMaps(s.options, id);
          if (_rasterUrl[id] != want || (want != null && _rasterBelow[id] != belowMaps)) {
            if (_rasterUrl.containsKey(id)) {
              final n = _rasterUrl[id]!.startsWith('img:') ? 1 : splitTileTemplates(_rasterUrl[id]!).length;
              for (var i = 0; i < n; i++) {
                await c.removeLayer(i == 0 ? layer : '$layer~$i');
                await c.removeSource(i == 0 ? source : '$source~$i');
              }
              _rasterUrl.remove(id);
            }
            if (want != null) {
              // place it below the next data layer above it in the same group (above or below the
              // user's maps), otherwise at the top of its group
              final above = [
                for (final (o, _, _) in rasterOverlays.skipWhile((x) => x.$1 != id).skip(1))
                  if (_rasterUrl.containsKey(o) && _rasterBelow[o] == belowMaps) 'intel-$o',
              ];
              final below = above.isNotEmpty ? above.first : (belowMaps ? _firstAboveAnchor() : 'u-fire-heat');
              if (want.startsWith('img:')) {
                await c.addImageSource(
                  source,
                  pic!,
                  LatLngQuad(
                    topLeft: LatLng(g!.north, g.west),
                    topRight: LatLng(g.north, g.east),
                    bottomRight: LatLng(g.south, g.east),
                    bottomLeft: LatLng(g.south, g.west),
                  ),
                );
                await c.addImageLayerBelow(layer, source, below);
                await c.setLayerProperties(layer, RasterLayerProperties(rasterOpacity: opacity, rasterFadeDuration: 0, rasterResampling: 'nearest'));
              } else {
                // parts in order, each below the previous: the first part is on top and named
                // like the layer, so layers above can still be placed relative to it
                final parts = splitTileTemplates(want);
                for (var i = 0; i < parts.length; i++) {
                  final src = i == 0 ? source : '$source~$i', lay = i == 0 ? layer : '$layer~$i';
                  await c.addSource(
                    src,
                    RasterSourceProperties(
                      tiles: [parts[i]],
                      tileSize: rasterTileSize(id).toDouble(),
                      minzoom: rasterMinZoom(id).toDouble(),
                      maxzoom: maxZoom.toDouble(),
                      attribution: i == 0 ? attribution : null,
                    ),
                  );
                  await c.addRasterLayer(
                    src,
                    lay,
                    RasterLayerProperties(rasterOpacity: opacity, rasterFadeDuration: 0),
                    belowLayerId: i == 0 ? below : (i == 1 ? layer : '$layer~${i - 1}'),
                  );
                }
              }
              _rasterUrl[id] = want;
              _rasterOpacity[id] = opacity;
              _rasterBelow[id] = belowMaps;
            }
          } else if (want != null && _rasterOpacity[id] != opacity) {
            final n = want.startsWith('img:') ? 1 : splitTileTemplates(want).length;
            for (var i = 0; i < n; i++) {
              await c.setLayerProperties(i == 0 ? layer : '$layer~$i', RasterLayerProperties(rasterOpacity: opacity));
            }
            _rasterOpacity[id] = opacity;
          }
        }
      } while (_rasterAgain && mounted);
    } on Object catch (e) {
      debugPrint('raster layers: $e');
    } finally {
      _rasterBusy = false;
    }
  }

  Future<void> _pushRoute({bool force = false}) async {
    if (route.navigating != _navHeld) _navChanged();
    // navigation notifies on every fix: the line itself only changes with a new route
    if (!force && identical(route.result, _shownRoute)) return;
    _shownRoute = route.result;
    await _setSource(UserSource.route, route.features());
    if (mounted) setState(() {});
  }

  /// Navigation keeps GPS on with the screen locked (notification), like a track recording.
  Future<void> _navChanged() async {
    _navHeld = route.navigating;
    final loc = ref.read(locationProvider.notifier);
    if (!_navHeld) return loc.release('route');
    setState(() => follow = true);
    if (await loc.hold('route')) {
      final p = ref.read(locationProvider).position;
      if (p != null) route.onFix([p.longitude, p.latitude]);
      if (!await batteryUnrestricted() && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            persist: false,
            duration: const Duration(seconds: 8),
            content: Text(tr('Battery optimisation is on: some phones stop GPS when the screen is locked.')),
            action: SnackBarAction(label: tr('Allow'), onPressed: askBatteryUnrestricted),
          ),
        );
      }
      return;
    }
    route.stopNav();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(ref.read(locationProvider).statusText))));
    }
  }

  Future<void> _highlight(Map<String, Object?>? geometry) => _setSource(
    UserSource.selection,
    featureCollection([
      if (geometry != null) {'type': 'Feature', 'properties': {}, 'geometry': geometry},
    ]),
  );

  void _setAnnotationsVisible(bool v) {
    ref.read(annotationsVisibleProvider.notifier).state = v;
    for (final id in ['u-ann-fill', 'u-ann-line', 'u-ann-point', if (ref.read(userLabelsVisibleProvider)) 'u-ann-label']) {
      controller?.setLayerVisibility(id, v);
    }
  }

  void _setReferenceVisible(String id, bool v) {
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(refLayers: v ? {...s.refLayers, id}.toList() : ([...s.refLayers]..remove(id))));
    for (final l in built.mapLayerIds[refKey(id)] ?? const <String>[]) {
      controller?.setLayerVisibility(l, v);
    }
    setState(() {}); // attribution
  }

  void _setLabelsVisible(bool v) {
    ref.read(userLabelsVisibleProvider.notifier).state = v;
    for (final id in kUserLabelLayers) {
      controller?.setLayerVisibility(id, v && (id != 'u-ann-label' || ref.read(annotationsVisibleProvider)));
    }
  }

  // ------------------------------------------------------------------ camera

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

  bool _consumeTarget() {
    final t = ref.read(mapTargetProvider);
    if (t == null || controller == null) return false;
    ref.read(mapTargetProvider.notifier).state = null;
    _goTo(t, animate: false);
    return true;
  }

  void _goTo(MapTarget t, {bool animate = true}) {
    final b = t.bounds;
    follow = false;
    // A long flight loads tiles for every place it passes over: the map goes blank and seems stuck
    // (an entered coordinate far away). Jump when the target is more than ~2 screens off.
    final cam = camera.value;
    final screen = metersPerPixel(cam.lat, cam.zoom) * MediaQuery.sizeOf(context).width;
    if (distance([cam.lon, cam.lat], [(b[0] + b[2]) / 2, (b[1] + b[3]) / 2]) > 2 * screen) animate = false;
    if ((b[2] - b[0]).abs() < 1e-7 && (b[3] - b[1]).abs() < 1e-7) {
      final u = CameraUpdate.newLatLngZoom(LatLng(b[1], b[0]), math.max(t.zoom ?? 16, camera.value.zoom));
      animate ? controller?.animateCamera(u) : controller?.moveCamera(u);
    } else {
      _fitBounds(
        LatLngBounds(southwest: LatLng(b[1], b[0]), northeast: LatLng(b[3], b[2])),
        animate: animate,
      );
    }
    _highlight(t.highlight);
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
        : CameraUpdate.newLatLngBounds(b, left: 40, top: 120, right: 72, bottom: 160);
    animate ? c.animateCamera(update) : c.moveCamera(update);
  }

  void _onCameraMove(CameraPosition pos) =>
      camera.value = CameraState(lat: pos.target.latitude, lon: pos.target.longitude, zoom: pos.zoom, bearing: pos.bearing);

  Timer? _loadingTimer;

  void _setLoading(bool v) {
    _loadingTimer?.cancel();
    loading.value = v;
    // onMapIdle is not always delivered (e.g. tiles already cached): never leave the badge stuck.
    if (v) _loadingTimer = Timer(const Duration(seconds: 8), () => loading.value = false);
  }

  void _onMoveStarted(CameraMoveReason reason) {
    _setLoading(true);
    if (reason == CameraMoveReason.gesture && follow) setState(() => follow = false);
  }

  Future<void> _myLocation() async {
    final loc = ref.read(locationProvider.notifier);
    if (follow) {
      setState(() => follow = false);
      return;
    }
    final ok = await loc.start(background: ref.read(locationProvider).background);
    if (!mounted) return;
    final g = ref.read(locationProvider);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          content: Text(g.statusText),
          action: g.status == GpsStatus.deniedForever || g.status == GpsStatus.serviceDisabled
              ? SnackBarAction(label: tr('Settings'), onPressed: loc.openSettings)
              : null,
        ),
      );
      return;
    }
    setState(() => follow = true);
    final pos = g.position;
    if (pos != null) {
      controller?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), math.max(16, camera.value.zoom)));
    } else {
      _zoomOnFix = true;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Waiting for a GPS fix… go outside or near a window.'))));
    }
  }

  // ------------------------------------------------------------------ taps

  Future<void> _onTap(math.Point<double> point, LatLng latLng) async {
    final c = controller;
    if (c == null) return;
    final ll = [latLng.longitude, latLng.latitude];
    const tol = 14.0;
    final rect = Rect.fromLTRB(point.x - tol, point.y - tol, point.x + tol, point.y + tol);
    if (panel == _Panel.tool) {
      final hits = await c.queryRenderedFeaturesInRect(rect, ['u-toolv'], null);
      final i = hits.map((h) => ((h as Map)['properties'] as Map?)?['i']).whereType<num>().firstOrNull;
      i != null ? tool.select(i.toInt()) : tool.add(ll);
      return;
    }
    if (panel == _Panel.route) return;
    final ids = [...built.userQueryableLayerIds, ...built.queryableLayerIds];
    final hits = await c.queryRenderedFeaturesInRect(rect, ids, null);
    final picks = <({String layerUid, int fid})>[];
    final overlayHits = <Map>[];
    String? annId, trackId;
    Map? fire;
    for (final h in hits) {
      final props = (h is Map ? h['properties'] : null) as Map?;
      if (props == null) continue;
      if (props['sensor'] != null && props['ms'] != null && fire == null) fire = h as Map;
      annId ??= props['ann_id'] as String?;
      trackId ??= props['track_id'] as String?;
      final uid = props['wmp_layer'];
      final fid = props['wmp_fid'];
      if (uid is String && fid is num && !picks.any((x) => x.layerUid == uid && x.fid == fid.toInt())) {
        picks.add((layerUid: uid, fid: fid.toInt()));
      } else if (props['ovl_id'] != null && !overlayHits.any((o) => o['ovl_id'] == props['ovl_id'] && o['ovl_fid'] == props['ovl_fid'])) {
        overlayHits.add(props);
      }
    }
    if (!mounted) return;
    // switched-on raster layers (monthly rainfall, land cover, rain now) are read at the point too, so a
    // project feature underneath never hides them
    final zoom = camera.value.zoom;
    final readings = readableLayersOn(ref.read(intelProvider)).isEmpty ? null : PointDataCard(lonLat: ll, zoom: zoom);
    if (annId != null) return _openAnnotation(annId);
    if (fire != null) {
      final fp = fire['properties'] as Map;
      final lonLat = fp['lon'] is num && fp['lat'] is num ? [(fp['lon'] as num).toDouble(), (fp['lat'] as num).toDouble()] : ll;
      return showFireDetection(
        context,
        (fire['properties'] as Map).cast<String, Object?>(),
        lonLat,
        dms: ref.read(settingsProvider).coordFormat == 'dms',
      );
    }
    if (trackId != null) return _openTrack(trackId);
    if (overlayHits.isNotEmpty) {
      await _highlight(
        hits
            .whereType<Map>()
            .where((h) => (h['properties'] as Map?)?['ovl_id'] != null)
            .map((h) => h['geometry'])
            .whereType<Map>()
            .firstOrNull
            ?.cast<String, Object?>(),
      );
      await _showOverlayFeatures(overlayHits, header: readings);
      await _highlight(null);
    } else if (picks.isNotEmpty && widget.project != null && manifest != null) {
      await _highlight(_wmpGeometry(picks.first));
      if (!mounted) return;
      await showFeatureSheet(
        context,
        projectDir: widget.project!.dir,
        manifest: manifest!,
        picks: picks,
        header: readings,
        markers: [
          for (final a in ref.read(annotationsProvider))
            if (a.geometryType == 'Point') a,
        ],
      );
      await _highlight(null);
    } else {
      // nothing drawn was hit: what the switched-on data layers say under the finger
      if (readings != null) await showPointData(context, lonLat: ll, zoom: zoom);
    }
  }

  /// Full-precision geometry from the GeoPackage (the map copy may be simplified).
  Map<String, Object?>? _wmpGeometry(({String layerUid, int fid}) pick) {
    final layer = manifest?.layer(pick.layerUid);
    if (layer == null || widget.project == null) return null;
    final path = p.join(widget.project!.dir, 'data', 'vectors.gpkg');
    if (!File(path).existsSync()) return null;
    final r = GpkgReader(path);
    try {
      return r.byWmpFid(layer, pick.fid)?.geometry.toGeoJson();
    } catch (_) {
      return null;
    } finally {
      r.close();
    }
  }

  Future<void> _openAnnotation(String id) async {
    final a = ref.read(annotationsProvider.notifier).byId(id);
    if (a == null) return;
    await _highlight(a.geometry);
    if (!mounted) return;
    final action = await showAnnotationDetails(context, ref, id);
    await _highlight(null);
    final cur = ref.read(annotationsProvider.notifier).byId(id);
    if (cur == null || !mounted) return;
    switch (action) {
      case AnnotationAction.zoomTo:
        _goTo(MapTarget.geometry(cur.geometry));
      case AnnotationAction.moveToCenter:
        final old = [...cur.point];
        cur.coordinates = [_center];
        ref.read(annotationsProvider.notifier).upsert(cur);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            persist: false,
            content: Text('Moved "${cur.displayName}" to the crosshair'),
            action: SnackBarAction(
              label: tr('Undo'),
              onPressed: () {
                cur.coordinates = [old];
                ref.read(annotationsProvider.notifier).upsert(cur);
              },
            ),
          ),
        );
      case AnnotationAction.editShape:
        final mode = cur.kind == AnnotationKind.measurement
            ? (cur.geometryType == 'Polygon' ? ToolMode.measureArea : ToolMode.measureLine)
            : (cur.geometryType == 'Polygon' ? ToolMode.drawPolygon : ToolMode.drawLine);
        _startTool(mode, edit: cur);
      case null:
        break;
    }
  }

  Future<void> _openTrack(String id) async {
    final t = (ref.read(tracksProvider).value ?? const <Track>[]).where((t) => t.id == id).firstOrNull;
    if (t == null) return;
    await _highlight(t.toFeature()?['geometry'] as Map<String, Object?>?);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.route),
              title: Text(t.name),
              subtitle: Text('${formatDistance(t.meters)} · ${formatDuration(t.moving)} moving · ${t.pointCount} points'),
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text(tr('Hide from map')),
              onTap: () {
                ref.read(visibleTracksProvider.notifier).set(t.id, false);
                Navigator.pop(c);
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(tr('Open tracking')),
              onTap: () {
                Navigator.pop(c);
                showTrackingSheet(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    await _highlight(null);
  }

  Future<void> _showOverlayFeatures(List<Map> hits, {Widget? header}) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.45,
      builder: (_, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          ?header,
          for (final h in hits) ...[
            Text('${h['name'] ?? 'Feature'}', style: Theme.of(c).textTheme.titleLarge),
            Text(widget.overlays.where((o) => o.id == h['ovl_id']).firstOrNull?.name ?? '', style: Theme.of(c).textTheme.bodySmall),
            const Divider(),
            for (final e in h.entries)
              if (!{'ovl_id', 'ovl_fid', 'name'}.contains(e.key) && e.value != null && '${e.value}'.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 120, child: Text('${e.key}', style: Theme.of(c).textTheme.bodySmall)),
                      Expanded(child: SelectableText('${e.value}')),
                    ],
                  ),
                ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    ),
  );

  // ------------------------------------------------------------------ tools

  void _startTool(ToolMode m, {Annotation? edit}) {
    route.clear();
    tool.start(m, edit: edit);
    setState(() => panel = _Panel.tool);
    if (edit != null) _goTo(MapTarget.geometry(edit.geometry));
    _highlight(null);
  }

  void _closeTool() {
    tool.close();
    setState(() => panel = _Panel.toolbar);
  }

  Future<void> _finishTool() async {
    if (!tool.canFinish) return;
    final pts = [
      for (final c in tool.points) [...c],
    ];
    final edit = tool.editing;
    if (edit != null) {
      edit.coordinates = pts;
      ref.read(annotationsProvider.notifier).upsert(edit);
      _closeTool();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "${edit.displayName}"')));
      return;
    }
    final m = tool.mode;
    final draft = Annotation(
      id: newId(),
      kind: m.isMeasure ? AnnotationKind.measurement : AnnotationKind.drawing,
      geometryType: m.geometryType,
      coordinates: pts,
      color: m.isMeasure ? '#1E88E5' : '#E53935',
      symbol: 'circle',
    );
    if (m.isMeasure) {
      final save = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(m == ToolMode.measureArea ? 'Area' : 'Distance'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (m == ToolMode.measureArea) ...[
                Text(formatArea(draft.area), style: Theme.of(c).textTheme.headlineSmall),
                Text(
                  '${(draft.area).toStringAsFixed(1)} m² · ${(draft.area / 10000).toStringAsFixed(4)} ha · ${(draft.area / 1e6).toStringAsFixed(6)} km²',
                ),
                const SizedBox(height: 8),
                Text('Perimeter ${formatDistance(draft.length)}'),
              ] else ...[
                Text(formatDistance(draft.length), style: Theme.of(c).textTheme.headlineSmall),
                Text('${draft.length.toStringAsFixed(2)} m · ${pts.length - 1} segment(s)'),
              ],
              const SizedBox(height: 8),
              Text(tr('Geodesic (WGS84 ellipsoid).'), style: Theme.of(c).textTheme.bodySmall),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Done'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save'))),
          ],
        ),
      );
      if (save != true || !mounted) {
        if (save == false) _closeTool();
        return;
      }
    }
    if (!mounted) return;
    final a = await showAnnotationForm(
      context,
      draft,
      title: m.isMeasure
          ? 'Save measurement'
          : 'Save ${m.geometryType == 'Point'
                ? 'point'
                : m.geometryType == 'LineString'
                ? 'line'
                : 'polygon'}',
    );
    if (a == null) return; // keep the sketch so nothing is lost
    ref.read(annotationsProvider.notifier).upsert(a);
    _closeTool();
  }

  Future<void> _chooseTool({required bool measure}) async {
    final m = await showModalBottomSheet<ToolMode>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (mode, icon, sub)
                in measure
                    ? const [
                        (ToolMode.measureLine, Icons.straighten, 'Total length and each segment'),
                        (ToolMode.measureArea, Icons.square_foot, 'Area (m², ha, km²) and perimeter'),
                      ]
                    : const [
                        (ToolMode.drawPoint, Icons.place_outlined, 'A single point'),
                        (ToolMode.drawLine, Icons.timeline, 'A line through several points'),
                        (ToolMode.drawPolygon, Icons.pentagon_outlined, 'A closed area'),
                      ])
              ListTile(leading: Icon(icon), title: Text(mode.title), subtitle: Text(sub), onTap: () => Navigator.pop(c, mode)),
            if (!measure)
              ListTile(
                leading: const Icon(Icons.scatter_plot_outlined),
                title: Text(tr('Polygon from points')),
                subtitle: Text(tr('Markers checked in the field become one area; stray points are left out')),
                onTap: () => Navigator.pop(c, ToolMode.none),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (m == ToolMode.none) return _polygonFromPoints();
    if (m != null) _startTool(m);
  }

  Future<void> _polygonFromPoints() async {
    final draft = await showPolygonFromPoints(context, ref.read(annotationsProvider));
    if (draft == null || !mounted) return;
    final a = await showAnnotationForm(context, draft, title: tr('Save polygon'));
    if (a == null) return;
    ref.read(annotationsProvider.notifier).upsert(a);
    _goTo(MapTarget.geometry(a.geometry));
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    ref.listen(focusBoundsProvider, (_, next) {
      // after the tab switch has been laid out, so the camera fits the visible map
      if (next != null && controller != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusPending() : null);
      }
    });
    ref.listen(intelRequestProvider, (_, _) => WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _openIntel() : null));
    ref.listen(mapTargetProvider, (_, next) {
      if (next != null && controller != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _consumeTarget() : null);
      }
    });
    // basemap chosen elsewhere (Home tiles): show it on the live map
    ref.listen(settingsProvider.select((s) => s.basemap), (prev, next) {
      if (prev == next) return;
      final active = _activeBasemap?.layerId;
      for (final id in built.basemapLayerIds) {
        controller?.setLayerVisibility(id, id == active);
      }
      _checkOnline();
    });
    ref.listen(annotationsProvider, (_, _) => _pushAnnotations());
    ref.listen(visibleTracksProvider, (_, _) => _pushTracks());
    ref.listen(tracksProvider, (_, _) => _pushTracks());
    ref.listen(recorderProvider, (_, _) => _pushLive());
    ref.listen(locationProvider, (prev, next) {
      _pushGps();
      final p = next.position;
      if (p != null && p != prev?.position) route.onFix([p.longitude, p.latitude]);
    });
    ref.listen(compassProvider, (_, _) {
      if (_headingUp) _turnWithPhone();
      if (!_smooth.hasPosition) return;
      _updateHeading();
      _kickGps();
    });
    _landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    ref.listen(intelProvider, (a, b) {
      if (a?.results['firms'] != b.results['firms'] || a?.active != b.active || a?.opacity != b.opacity) _pushFire();
      if (a?.results != b.results || a?.active != b.active || a?.opacity != b.opacity || a?.options != b.options) _pushRasters();
    });
    final gps = ref.watch(locationProvider);
    final rec = ref.watch(recorderProvider);
    final settings = ref.watch(settingsProvider);
    final b = _bounds;
    final center = b == null
        ? const LatLng(-2.5, 118)
        : LatLng((b.southwest.latitude + b.northeast.latitude) / 2, (b.southwest.longitude + b.northeast.longitude) / 2);
    final scheme = Theme.of(context).colorScheme;
    final m = manifest;
    final title = m?.projectName ?? (widget.overlays.any((o) => o.onMap) ? tr('My data') : 'WanoMaps');
    final basemap = basemaps.where((x) => x.id == _activeId(settings.basemap)).firstOrNull;
    final intel = ref.watch(intelProvider);
    final clean = ref.watch(cleanMapProvider);
    return Scaffold(
      resizeToAvoidBottomInset: false, // see App: a keyboard must not resize the map
      body: Stack(
        children: [
          MapLibreMap(
            styleString: styleString,
            initialCameraPosition: CameraPosition(target: center, zoom: b == null ? 4 : 8),
            onMapCreated: (c) => controller = c,
            onStyleLoadedCallback: _onStyleLoaded,
            onMapClick: _onTap,
            compassEnabled: false, // own compass button (always visible, shows the bearing)
            attributionEnabled: false, // attribution is shown as text above the toolbar
            trackCameraPosition: true,
            onCameraMove: _onCameraMove,
            onCameraMoveStarted: _onMoveStarted,
            onMapIdle: () => _setLoading(false),
            onCameraIdle: () {
              final pos = controller?.cameraPosition;
              if (pos != null) _onCameraMove(pos);
            },
          ),
          if (!clean) const Crosshair(),
          // ---- top: search + status
          if (!clean)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Material(
                      elevation: 2,
                      shadowColor: Colors.black.withValues(alpha: 0.3),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Tok.r + 2),
                        side: BorderSide(color: WanoColors.of(context).border),
                      ),
                      color: scheme.surface,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(Tok.r + 2),
                        onTap: _search,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                          child: Row(
                            children: [
                              Icon(Icons.search, size: 21, color: WanoColors.of(context).muted),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                                    Text(
                                      tr('Search places, coordinates, features'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12, color: WanoColors.of(context).muted),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: tr('Workspace'),
                                icon: const Icon(Icons.folder_open_outlined),
                                onPressed: () => ref.read(currentTabProvider.notifier).state = kTabWorkspace,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // keep clear of the button column on the right (pills wrap to a new line instead)
                    Padding(
                      padding: const EdgeInsets.only(right: 64),
                      child: Wrap(
                        children: [
                          if (rec.status != RecStatus.idle)
                            StatusPill(
                              icon: rec.status == RecStatus.recording ? Icons.fiber_manual_record : Icons.pause,
                              color: const Color(0xFFD81B60),
                              label: '${rec.status == RecStatus.recording ? 'REC' : 'Paused'} · ${formatDistance(rec.stats.meters)}',
                              onTap: () => showTrackingSheet(context),
                            ),
                          if (intel.active.contains('firms')) _firePill(intel),
                          if (intel.active.contains('rain')) _rainPill(intel),
                          if (intel.active.contains('chirps')) _chirpsPill(intel),
                          if (intel.active.contains('landcover')) _landCoverPill(intel),
                          for (final w in waterLayers)
                            if (intel.active.contains(w.id)) _waterPill(w, intel.resultOf(w.id), scheme),
                          for (final g in govLayers)
                            if (intel.active.contains(g.def.id)) _govPill(g, intel.resultOf(g.def.id), scheme),
                          ValueListenableBuilder<bool?>(
                            valueListenable: online,
                            builder: (_, v, _) => v == false
                                ? StatusPill(
                                    icon: Icons.cloud_off,
                                    color: scheme.error,
                                    label: tr('Offline · cached tiles only'),
                                    onTap: _checkOnline,
                                  )
                                : const SizedBox.shrink(),
                          ),
                          if (basemap?.online == false && basemap?.kind != BasemapKind.none)
                            StatusPill(icon: Icons.download_done, label: tr('Offline basemap'), color: Colors.green.shade700),
                          ValueListenableBuilder<bool>(
                            valueListenable: loading,
                            builder: (_, v, _) => v ? StatusPill(icon: Icons.downloading, label: tr('Loading map…')) : const SizedBox.shrink(),
                          ),
                          if (gps.status != GpsStatus.off && gps.status != GpsStatus.active)
                            StatusPill(
                              icon: Icons.gps_off,
                              label: gps.statusText,
                              color: scheme.error,
                              onTap: ref.read(locationProvider.notifier).openSettings,
                            ),
                          if (gps.hasFix && (follow || rec.status != RecStatus.idle))
                            StatusPill(
                              icon: Icons.gps_fixed,
                              label: 'GPS ±${gps.position!.accuracy.round()} m',
                              color: gps.position!.accuracy <= 15
                                  ? Colors.green.shade700
                                  : (gps.position!.accuracy <= 40 ? Colors.orange.shade800 : scheme.error),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // ---- right column: grouped controls (rare actions live in the More menu)
          if (!clean)
            Positioned(
              right: 12,
              top: MediaQuery.paddingOf(context).top + 84,
              child: Column(
                children: [
                  MapControlGroup([
                    MapControl(tooltip: tr('Layers & legend'), onPressed: _openLayers, icon: const Icon(Icons.layers_outlined)),
                    MapControl(tooltip: tr('Basemap'), onPressed: _chooseBasemap, icon: const Icon(Icons.map_outlined)),
                    MapControl(
                      tooltip: tr('Map intelligence'),
                      active: intel.active.isNotEmpty,
                      onPressed: _openIntel,
                      icon: const Icon(Icons.satellite_alt_outlined),
                    ),
                    MapControl(tooltip: tr('More map actions'), onPressed: _moreActions, icon: const Icon(Icons.more_horiz)),
                  ]),
                  const SizedBox(height: Space.xs),
                  CompassButton(
                    camera: camera,
                    headingUp: _headingUp,
                    onPressed: _compassPressed,
                    after: [
                      MapControl(
                        tooltip: follow ? tr('Following your location (tap to stop)') : tr('My location'),
                        active: follow,
                        onPressed: _myLocation,
                        icon: Icon(follow ? Icons.my_location : (gps.hasFix ? Icons.location_searching : Icons.location_disabled_outlined)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (clean)
            Positioned(
              right: 12,
              bottom: 12 + MediaQuery.paddingOf(context).bottom,
              child: Opacity(
                opacity: 0.85,
                child: MapRoundButton(
                  tooltip: tr('Show buttons'),
                  onPressed: () => ref.read(cleanMapProvider.notifier).state = false,
                  child: const Icon(Icons.fullscreen_exit),
                ),
              ),
            ),
          // ---- bottom: scale, coordinates, attribution, toolbar / tool panel
          if (clean)
            Positioned(
              left: 12,
              bottom: 12 + MediaQuery.paddingOf(context).bottom,
              child: ScaleBar(camera: camera, onScaleTap: _askScale),
            ),
          if (!clean)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12, bottom: Space.s),
                      child: MapControlGroup([
                        MapControl(
                          tooltip: tr('Zoom in'),
                          onPressed: () => controller?.animateCamera(CameraUpdate.zoomIn()),
                          icon: const Icon(Icons.add),
                        ),
                        MapControl(
                          tooltip: tr('Zoom out'),
                          onPressed: () => controller?.animateCamera(CameraUpdate.zoomOut()),
                          icon: const Icon(Icons.remove),
                        ),
                      ]),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        ScaleBar(camera: camera, onScaleTap: _askScale),
                        const Spacer(),
                        _CoordChip(
                          camera: camera,
                          format: settings.coordFormat,
                          onToggle: () {
                            ref.read(settingsProvider.notifier).update((s) => s.copyWith(coordFormat: nextCoordFormat(s.coordFormat)));
                          },
                        ),
                      ],
                    ),
                  ),
                  _Attribution(text: _attributionText(basemap), onTap: _showAttributions),
                  switch (panel) {
                    _Panel.toolbar => _Toolbar(
                      onMark: _addMarker,
                      onMarkLong: () => _addMarker(ask: true),
                      onMeasure: () => _chooseTool(measure: true),
                      onDraw: () => _chooseTool(measure: false),
                      onTrack: () => showTrackingSheet(context),
                      onRoute: () => setState(() {
                        tool.close();
                        panel = _Panel.route;
                      }),
                      recording: rec.status != RecStatus.idle,
                      enabled: settings.tool,
                    ),
                    _Panel.tool => _ToolPanel(
                      tool: tool,
                      onAdd: () => tool.add(_center),
                      onMove: () => tool.moveSelected(_center),
                      onFinish: _finishTool,
                      onClose: _closeTool,
                    ),
                    _Panel.route => ListenableBuilder(
                      listenable: route,
                      builder: (_, _) => RoutePanel(
                      route: route,
                      center: () => _center,
                      gpsFix: () {
                        final pos = ref.read(locationProvider).position;
                        return pos == null ? null : [pos.longitude, pos.latitude];
                      },
                      onStartGps: () => ref.read(locationProvider.notifier).start(),
                        onFit: (bbox) => _fitBounds(LatLngBounds(southwest: LatLng(bbox[1], bbox[0]), northeast: LatLng(bbox[3], bbox[2]))),
                      onClose: () => setState(() {
                        route.clear();
                        panel = _Panel.toolbar;
                      }),
                    ),
                    ),
                  },
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Rarely used map actions, kept off the screen until asked for.
  Future<void> _moreActions() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            SheetHeader(title: tr('Map')),
              Panel(
                children: [
              for (final (id, icon, label) in [
                ('print', Icons.print_outlined, 'Print map (PDF)'),
                ('export', Icons.ios_share, 'Export my data'),
                ('fit', Icons.fit_screen_outlined, 'Zoom to data'),
                ('clean', Icons.fullscreen, 'Hide buttons (clean map)'),
              ])
                ListTile(leading: Icon(icon), title: Text(tr(label)), onTap: () => Navigator.pop(c, id)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'print':
        _printMap();
      case 'export':
        exportUserData(
          context,
            annotations: ref.read(annotationsProvider),
            tracks: ref.read(tracksProvider).value ?? const <Track>[],
          baseName: 'WanoMaps data',
        );
      case 'fit':
        _fit();
      case 'clean':
        ref.read(cleanMapProvider.notifier).state = true;
    }
  }

  static Uint8List? _logo;

  /// The WanoMaps mark for the printed sheet's watermark (null if the asset is missing).
  Future<Uint8List?> _printLogo() async {
    try {
      return _logo ??= (await rootBundle.load('assets/brand/mark_gold.png')).buffer.asUint8List();
    } on Object {
      return null;
    }
  }

  Widget _firePill(IntelState s) {
    final r = s.resultOf('firms');
    final data = Theme.of(context).extension<DataColors>();
    return StatusPill(
      icon: switch (r.status) {
        FetchStatus.loading => Icons.downloading,
        FetchStatus.error => Icons.cloud_off,
        _ => Icons.local_fire_department,
      },
      color: r.status == FetchStatus.error ? Theme.of(context).colorScheme.error : data?.observation,
      label: switch (r.status) {
        FetchStatus.loading => r.features.isEmpty ? 'Fires · loading…' : 'Fires · ${r.count} · updating…',
        FetchStatus.ok => 'Fires · ${r.count} · ${s.window.label}${r.message.isEmpty ? '' : ' · offline copy'}',
        FetchStatus.empty => 'Fires · none · ${s.window.label}',
        FetchStatus.error => 'Fires · no data',
        FetchStatus.idle => 'Fires',
      },
      onTap: () => showDatasetDetails(context, allDatasets.firstWhere((d) => d.id == 'firms')),
    );
  }

  Widget _rainPill(IntelState s) {
    final r = s.resultOf('rain');
    final t = r.validTime;
    return StatusPill(
      icon: switch (r.status) {
        FetchStatus.loading => Icons.downloading,
        FetchStatus.error => Icons.cloud_off,
        _ => Icons.water_drop_outlined,
      },
      color: r.status == FetchStatus.error ? Theme.of(context).colorScheme.error : const Color(0xFF1565C0),
      label: r.status == FetchStatus.error
          ? tr('Rain · no data')
          : t == null
          ? tr('Rain · loading…')
          : trf('Rain · {time} ({ago})', {'time': rainTimeLabel(t), 'ago': agoText(t)}),
      onTap: () => showDatasetDetails(context, allDatasets.firstWhere((d) => d.id == 'rain')),
    );
  }

  Widget _chirpsPill(IntelState s) {
    final r = s.resultOf('chirps');
    final t = r.validTime;
    return StatusPill(
      icon: switch (r.status) {
        FetchStatus.loading => Icons.downloading,
        FetchStatus.error => Icons.cloud_off,
        _ => Icons.calendar_month_outlined,
      },
      color: r.status == FetchStatus.error ? Theme.of(context).colorScheme.error : const Color(0xFF35978F),
      label: r.status == FetchStatus.error
          ? tr('Monthly rainfall · no data')
          : t == null
          ? tr('Monthly rainfall · loading…')
          : trf('Monthly rainfall · {month}', {'month': monthLabel(t.year, t.month)}),
      onTap: () => showDatasetDetails(context, allDatasets.firstWhere((d) => d.id == 'chirps')),
    );
  }

  /// Government map pill: red with "no data" when the server failed, so an empty map is not read
  /// as "nothing here".
  Widget _govPill(GovLayer g, LayerResult r, ColorScheme scheme) {
    final failed = r.status == FetchStatus.error;
    return StatusPill(
      icon: switch (r.status) {
        FetchStatus.loading => Icons.downloading,
        FetchStatus.error => Icons.cloud_off,
        _ => switch (g.def.category) {
            DataCategory.geology => Icons.water_outlined,
            DataCategory.flood => Icons.flood_outlined,
            _ => Icons.assignment_outlined,
          },
      },
      color: failed ? scheme.error : Color(g.legend.first.$2 | 0xFF000000),
      label: failed ? trf('{name} · no data', {'name': tr(g.theme)}) : tr(g.theme),
      onTap: () => showDatasetDetails(context, g.def),
    );
  }

  /// Flood & water pill; a model layer says so in its name, a failed server says "no data".
  Widget _waterPill(WaterLayer w, LayerResult r, ColorScheme scheme) {
    final failed = r.status == FetchStatus.error;
    return StatusPill(
      icon: failed ? Icons.cloud_off : Icons.flood_outlined,
      color: failed ? scheme.error : Color(w.color),
      label: failed ? trf('{name} · no data', {'name': tr(w.theme)}) : tr(w.theme),
      onTap: () => showDatasetDetails(context, w.def),
    );
  }

  Widget _landCoverPill(IntelState s) {
    final failed = s.resultOf('landcover').status == FetchStatus.error;
    final label = trf('Land cover {year}', {'year': landCoverYear(s.options)});
    return StatusPill(
      icon: failed ? Icons.cloud_off : Icons.forest_outlined,
      color: failed ? Theme.of(context).colorScheme.error : const Color(0xFF358221),
      label: failed ? trf('{name} · no data', {'name': label}) : label,
      onTap: () => showDatasetDetails(context, allDatasets.firstWhere((d) => d.id == 'landcover')),
    );
  }

  Future<void> _openIntel() => showIntelCatalog(context, onBasemap: (id) => _setBasemap(id), centre: () => _center);

  /// [drawnOnly]: only layers that actually have something on the map (for the printed sheet).
  String _attributionText(BasemapDef? b, {bool drawnOnly = false}) {
    final s = ref.read(intelProvider);
    bool shown(String id) {
      if (!s.active.contains(id)) return false;
      return !drawnOnly || s.resultOf(id).drawn;
    }

    final parts = <String>[
      if (b != null && b.attribution.isNotEmpty) b.attribution,
      if (widget.project != null) 'Project data: ${manifest?.projectName ?? 'WMP'}',
      if (ref.read(settingsProvider).refLayers.any((id) => built.mapLayerIds.containsKey(refKey(id)))) kRefAttribution,
      if (shown('firms')) 'Fires: NASA FIRMS',
      for (final (id, _, attribution) in rasterOverlays)
        if (shown(id)) attribution,
    ];
    return parts.isEmpty ? 'WanoMaps' : parts.join(' · ');
  }

  void _showAttributions() {
    final b = _activeBasemap;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(tr('Map data & credits'), style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (b != null) ListTile(title: Text('Basemap: ${b.name}'), subtitle: Text(b.attribution.isEmpty ? '—' : b.attribution)),
            if (route.result != null)
              ListTile(title: Text(tr('Route')), subtitle: Text(tr('Valhalla (FOSSGIS server) · data © OpenStreetMap contributors'))),
            ListTile(title: Text(tr('Map engine')), subtitle: Text(tr('MapLibre Native (BSD)'))),
            ListTile(title: Text(tr('Place search')), subtitle: Text(tr('Nominatim · © OpenStreetMap contributors, ODbL'))),
          ],
        ),
      ),
    );
  }

  Future<void> _search() async {
    final t = await showSearchSheet(context, manifest: manifest, center: _center);
    if (t != null && mounted) _goTo(t);
  }

  /// Mark button: crosshair, GPS or typed coordinates (Settings ▸ Map tools; long-press always asks).
  Future<void> _addMarker({bool ask = false}) async {
    final pref = ref.read(settingsProvider).markerSource;
    final source = !ask && pref == 'crosshair'
        ? MarkSource.crosshair
        : !ask && pref == 'gps'
        ? MarkSource.gps
        : await showMarkSourceSheet(context);
    if (source == null || !mounted) return;
    List<double> pos;
    var notes = '';
    switch (source) {
      case MarkSource.crosshair:
        pos = _center;
      case MarkSource.gps:
        final fix = await pickGpsPosition(context, ref);
        if (fix == null || !mounted) return;
        pos = fix.$1;
        notes = trf('Position from GPS, accuracy ±{m} m', {'m': fix.$2.round()});
        _goTo(MapTarget.point(pos[0], pos[1], zoom: math.max(camera.value.zoom, 16)));
      case MarkSource.photo:
        final fix = await pickGpsPosition(context, ref);
        if (fix == null || !mounted) return;
        pos = fix.$1;
        _goTo(MapTarget.point(pos[0], pos[1], zoom: math.max(camera.value.zoom, 16)));
        final photo = await captureMarkerPhoto(context, ref, markerLonLat: pos, gpsFix: fix);
        if (photo == null || !mounted) return;
        await _saveMarker(pos, trf('Position from GPS, accuracy ±{m} m', {'m': fix.$2.round()}), photos: [photo]);
        return;
      case MarkSource.coordinates:
        final r = await showCoordinateInput(context);
        if (r == null || !mounted) return;
        pos = r.$1;
        _goTo(MapTarget.point(pos[0], pos[1], zoom: math.max(camera.value.zoom, 15)));
        if (r.$3 == CoordinateAction.show) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              persist: false,
              duration: const Duration(seconds: 8),
              content: Text(formatPosition(pos[0], pos[1], ref.read(settingsProvider).coordFormat)),
              action: SnackBarAction(label: tr('Add marker'), onPressed: () => _saveMarker(pos, 'Entered coordinate: ${r.$2}')),
            ),
          );
          return;
        }
        notes = 'Entered coordinate: ${r.$2}';
    }
    await _saveMarker(pos, notes);
  }

  Future<void> _saveMarker(List<double> pos, String notes, {List<String> photos = const []}) async {
    final a = await addMarkerAt(context, ref, pos, notes: notes, photos: photos);
    if (a == null) {
      // form cancelled: a photo taken for it is not kept
      for (final f in photos) {
        ref.read(annotationsProvider.notifier).deletePhotoFile(f);
      }
    }
    if (a != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          content: Text(trf('Marker "{name}" added', {'name': a.displayName})),
          action: SnackBarAction(label: tr('Undo'), onPressed: () => ref.read(annotationsProvider.notifier).remove(a.id)),
        ),
      );
    }
  }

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

  /// Opacity of a WMP layer or imported file, from the layer panel: live on the map, and kept for
  /// print and for the next map build.
  void _setOpacity(String key, double opacity) {
    ref.read(layerOpacityProvider.notifier).state = {...ref.read(layerOpacityProvider), key: opacity};
    _applyOpacity(key, opacity);
  }

  void _applyOpacity(String key, double opacity) {
    // maplibre_gl sends every property of the layer (unset ones as null = MapLibre's default), so a
    // fill whose colour was not passed turned black: send the whole layer with only the opacity changed
    final byId = {for (final l in (built.style['layers'] as List).cast<Map>()) l['id']: l};
    final visible = widget.overlays.any((o) => o.id == key)
        ? !ref.read(hiddenOverlaysProvider).contains(key)
        : (ref.read(visibilityProvider)[key] ?? (manifest == null ? true : effectiveVisibility(manifest!)[key] ?? true));
    fadedPaint(built, key, opacity).forEach((id, paint) {
      final (type, v) = paint;
      final l = byId[id];
      final json = <String, dynamic>{
        ...?(l?['layout'] as Map?)?.cast<String, dynamic>(),
        ...?(l?['paint'] as Map?)?.cast<String, dynamic>(),
        ...v,
        'visibility': visible ? 'visible' : 'none',
      };
      final props = switch (type) {
        'fill' => FillLayerProperties.fromJson(json),
        'line' => LineLayerProperties.fromJson(json),
        'circle' => CircleLayerProperties.fromJson(json),
        'symbol' => SymbolLayerProperties.fromJson(json),
        'raster' => RasterLayerProperties.fromJson(json),
        _ => null,
      };
      if (props != null) controller?.setLayerProperties(id, props);
    });
  }

  /// New drawing order of imported files: saved, then the map is rebuilt in that order (MapLibre
  /// cannot move layers), keeping the camera where it is.
  void _setOverlayOrder(List<OverlayItem> bottomFirst) {
    final store = ref.read(overlayStoreProvider).value;
    if (store == null) return;
    store.setDrawOrder(bottomFirst);
    final cam = camera.value;
    ref.read(mapTargetProvider.notifier).state = MapTarget(bounds: [cam.lon, cam.lat, cam.lon, cam.lat], zoom: cam.zoom);
    ref.invalidate(overlaysProvider);
  }

  void _showNotes() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(tr('Styling notes'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final n in built.notes) ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text(n)),
      ],
    ),
  );

  void _openLayers() {
    final m = manifest;
    final effective = m == null ? const <String, bool>{} : effectiveVisibility(m);
    final anns = ref.read(annotationsProvider);
    final tracks = ref.read(tracksProvider).value ?? const <Track>[];
    showLayerPanel(
      context,
      manifest: m,
      styles: styles,
      visibleOf: (uid) => ref.read(visibilityProvider)[uid] ?? effective[uid] ?? true,
      onToggle: _setVisible,
      overlays: widget.overlays.where((o) => o.onMap).toList(),
      overlayVisible: (id) => !ref.read(hiddenOverlaysProvider).contains(id),
      onOverlayToggle: _setOverlayVisible,
      opacityOf: (key) => ref.read(layerOpacityProvider)[key] ?? 1,
      onOpacity: _setOpacity,
      onOverlayOrder: _setOverlayOrder,
      data: [
        for (final (id, _, _) in rasterOverlays.reversed) // top first, as drawn
          if (ref.read(intelProvider).active.contains(id))
            DataLayerEntry(
              title: tr(allDatasets.firstWhere((d) => d.id == id).name),
              below: () => rasterBelowMaps(ref.read(intelProvider).options, id),
              onBelow: (v) => ref.read(intelProvider.notifier).setOption(id, belowMapsKey(id), v ? 'on' : 'off'),
            ),
      ],
      reference: [
        for (final (id, name, tileLayer, _) in kRefLayers)
          if (built.mapLayerIds.containsKey(refKey(id)))
            RefLayerEntry(
              id: id,
              icon: tileLayer == 'waterway' ? Icons.water_outlined : Icons.add_road,
              title: tr(name),
              below: ref.read(settingsProvider).refBelow.contains(id),
              visible: () => ref.read(settingsProvider).refLayers.contains(id),
              onToggle: (v) => _setReferenceVisible(id, v),
            ),
      ],
      onReferenceOrder: (below) {
        final cam = camera.value;
        ref.read(mapTargetProvider.notifier).state = MapTarget(bounds: [cam.lon, cam.lat, cam.lon, cam.lat], zoom: cam.zoom);
        ref.read(settingsProvider.notifier).update((s) => s.copyWith(refBelow: below.toList()));
      },
      userLayers: [
        UserLayerEntry(
          icon: Icons.place_outlined,
          title: tr('My markers & drawings'),
          subtitle: '${anns.length} item(s) · stored on this phone, not in the WMP',
          visible: () => ref.read(annotationsVisibleProvider),
          onToggle: _setAnnotationsVisible,
        ),
        UserLayerEntry(
          icon: Icons.label_outline,
          title: tr('Labels'),
          subtitle: tr('Names and sizes of drawings, markers and tracks · also on prints'),
          visible: () => ref.read(userLabelsVisibleProvider),
          onToggle: _setLabelsVisible,
        ),
        for (final t in tracks)
          UserLayerEntry(
            icon: Icons.route,
            title: t.name,
            subtitle: 'Track · ${formatDistance(t.meters)}',
            visible: () => ref.read(visibleTracksProvider).contains(t.id),
            onToggle: (v) => ref.read(visibleTracksProvider.notifier).set(t.id, v),
          ),
      ],
    );
  }

  Future<void> _chooseBasemap() async {
    final current = _activeId(ref.read(settingsProvider).basemap);
    final groups = <String, List<BasemapDef>>{};
    for (final b in basemaps) {
      (groups[b.group] ??= []).add(b);
    }
    final choice = await showModalBottomSheet<BasemapDef>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, sc) => ListView(
          controller: sc,
          children: [
            for (final g in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  g.key == 'Online' ? 'Online (needs internet; viewed tiles are cached)' : 'Offline',
                  style: Theme.of(c).textTheme.titleSmall?.copyWith(color: Theme.of(c).colorScheme.primary),
                ),
              ),
              for (final b in g.value)
                ListTile(
                  leading: Icon(
                    b.id == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: b.id == current ? Theme.of(c).colorScheme.primary : null,
                  ),
                  title: Text(b.name),
                  subtitle: Text([b.subtitle, if (b.attribution.isNotEmpty) b.attribution].join('\n'), maxLines: 3),
                  isThreeLine: b.attribution.isNotEmpty,
                  enabled: b.available,
                  onTap: () => Navigator.pop(c, b),
                ),
            ],
            ListTile(
              leading: Icon(Icons.info_outline),
              title: Text(tr('Offline basemaps')),
              subtitle: Text(tr('Open a raster .mbtiles file in Library to use it here without internet.')),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || choice.id == current) return;
    await _setBasemap(choice.id);
  }

  Future<void> _setBasemap(String basemapId) async {
    final b = basemaps.where((x) => x.id == basemapId).firstOrNull;
    if (b == null) return;
    if (kMemberBasemaps.contains(b.id) && !await requireMember(context, ref, 'The topographic map is for members.')) return;
    if (!mounted) return;
    for (final id in built.basemapLayerIds) {
      await controller?.setLayerVisibility(id, id == b.layerId);
    }
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: b.id));
    _checkOnline();
  }

  // ------------------------------------------------------------------ print (georeferenced PDF)

  Completer<void>? _styleSwap;
  bool _restoringStyle = false, _printing = false;

  void _reapplyVisibility() {
    ref.read(layerOpacityProvider).forEach(_applyOpacity);
    final active = _activeBasemap?.layerId;
    for (final id in built.basemapLayerIds) {
      controller?.setLayerVisibility(id, id == active);
    }
    ref.read(visibilityProvider).forEach((uid, v) {
      for (final id in built.mapLayerIds[uid] ?? const <String>[]) {
        controller?.setLayerVisibility(id, v);
      }
    });
    final hidden = ref.read(hiddenOverlaysProvider);
    for (final o in widget.overlays) {
      for (final id in built.mapLayerIds[o.id] ?? const <String>[]) {
        controller?.setLayerVisibility(id, !hidden.contains(o.id));
      }
    }
  }

  /// The current map as one style document (see print_style.dart).
  Future<Map<String, Object?>> _printStyleDoc() async {
    final settings = ref.read(settingsProvider);
    final fresh = buildProjectStyle(
      projectDir: widget.project?.dir,
      manifest: manifest,
      styles: styles,
      basemaps: basemaps,
      activeBasemap: _activeId(settings.basemap),
      glyphs: widget.glyphs,
      overlays: widget.overlays,
      hiddenOverlays: ref.read(hiddenOverlaysProvider),
      visibilityOverrides: ref.read(visibilityProvider),
      labelScale: settings.labelScale,
      opacity: ref.read(layerOpacityProvider),
      reference: settings.onlineServices,
      refOn: settings.refLayers,
      refBelow: settings.refBelow,
    );
    final s = ref.read(intelProvider);
    final rasters = <PrintRaster>[];
    final tmp = await getTemporaryDirectory();
    for (final (id, maxZoom, _) in rasterOverlays) {
      if (!s.active.contains(id)) continue;
      final r = s.resultOf(id), g = r.grid, pic = r.image;
      if (r.tiles != null) {
        rasters.add(
          PrintRaster.tiles(
            id,
            r.tiles!,
            maxZoom: maxZoom,
            opacity: s.opacityOf(id),
            tileSize: rasterTileSize(id),
            belowMaps: rasterBelowMaps(s.options, id),
          ),
        );
      } else if (pic != null && g != null) {
        final f = File(p.join(tmp.path, 'print-$id.png'))..writeAsBytesSync(pic);
        rasters.add(
          PrintRaster.image(
            id,
            fileUrl(f.path),
            [
            [g.west, g.north],
            [g.east, g.north],
            [g.east, g.south],
            [g.west, g.south],
            ],
            opacity: s.opacityOf(id),
            belowMaps: rasterBelowMaps(s.options, id),
          ),
        );
      }
    }
    final tracks = ref.read(tracksProvider).value ?? const <Track>[];
    final visibleTracks = ref.read(visibleTracksProvider);
    final fire = s.active.contains('firms')
        ? fireMapFeatures(s.resultOf('firms'), DateTime.now().toUtc(), s.opacityOf('firms'))
        : const <Map<String, Object?>>[];
    return printStyle(
      fresh.style,
      data: {
        UserSource.annotations: featureCollection(ref.read(annotationsProvider).map((a) => a.toFeature())),
        UserSource.tracks: featureCollection([for (final t in tracks.where((t) => visibleTracks.contains(t.id))) ?t.toFeature()]),
        kFireSource: featureCollection(fire),
      },
      rasters: rasters,
      annotationsVisible: ref.read(annotationsVisibleProvider),
      labelsVisible: ref.read(userLabelsVisibleProvider),
      markerDots: {
        for (final m in fresh.images)
          m.id: (
            color: '#${((parseWmpColor(m.fill) ?? 0xFF3B82F6) & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
            radius: math.max(3.0, m.sizePx / 2),
          ),
      },
    );
  }

  /// Type a map scale (1 : n): the map zooms so the screen shows it; printing uses the same scale.
  Future<void> _askScale() async {
    final c = controller;
    if (c == null) return;
    final now = screenScale(metersPerPixel(camera.value.lat, camera.value.zoom));
    final field = TextEditingController(text: scaleText(now).substring(2).replaceAll('.', ''));
    final n = await showDialog<double>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Map scale')),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(prefixText: '1 : ', helperText: tr('For example 25000, 50000 or 100000')),
          onSubmitted: (v) => Navigator.pop(d, double.tryParse(v.replaceAll(RegExp(r'[^0-9]'), ''))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, double.tryParse(field.text.replaceAll(RegExp(r'[^0-9]'), ''))), child: Text(tr('Apply'))),
        ],
      ),
    );
    field.dispose();
    if (n == null || n < 100 || !mounted) return;
    final zoom = (camera.value.zoom + math.log(now / n) / math.ln2).clamp(1.0, 22.0);
    await c.animateCamera(CameraUpdate.zoomTo(zoom));
  }

  Future<void> _printMap() async {
    final c = controller;
    if (c == null || !_ready || _printing) return;
    final themes = mapThemes(
      intel: ref.read(intelProvider),
      project: widget.project != null,
      imported: widget.overlays.any((o) => o.onMap && !ref.read(hiddenOverlaysProvider).contains(o.id)),
      marks: ref.read(annotationsVisibleProvider) && ref.read(annotationsProvider).isNotEmpty,
    );
    final opts = await showPrintOptions(context, defaultTitle: mapTitle(themes), utmGrid: ref.read(settingsProvider).coordFormat == 'utm');
    if (opts == null || !mounted) return;
    _printing = true;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context, rootNavigator: true);
    final status = ValueNotifier(tr('Drawing the map…'));
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                const CircularProgressIndicator(),
                const SizedBox(width: 18),
                Expanded(
                  child: ValueListenableBuilder(valueListenable: status, builder: (_, v, _) => Text(v)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (_headingUp) {
      _headingUp = false;
      ref.read(compassProvider.notifier).release();
    }
    final cam = c.cameraPosition ?? CameraPosition(target: LatLng(camera.value.lat, camera.value.lon), zoom: camera.value.zoom);
    final layout = printLayout(opts.paper, landscape: opts.landscape);
    final sized = snapshotPlan(
      frame: layout.map,
      viewWidth: MediaQuery.sizeOf(context).width,
      zoom: cam.zoom,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
      longSidePx: opts.paper == Paper.a3 ? 2600 : 2000,
    );
    // printed at the scale shown on screen (the 1 : n under the scale bar), so the sheet states a true scale
    final atScale = screenScale(metersPerPixel(cam.target.latitude, cam.zoom));
    final plan = (
      width: sized.width,
      height: sized.height,
      zoom: zoomForScale(scale: atScale, frameWmm: layout.map.w, widthPx: sized.width, lat: cam.target.latitude),
    );
    final extent = PrintExtent.around(
      lon: cam.target.longitude,
      lat: cam.target.latitude,
      widthM: plan.width * metresPerPixel(plan.zoom),
      heightM: plan.height * metresPerPixel(plan.zoom),
    );
    // The snapshotter always draws the MapLibre logo in the bottom-left corner: render a strip above and
    // below the frame (same centre) and cut both off, so the printed frame is exactly [extent].
    const logoStrip = 40;
    Uint8List? png;
    Object? error;
    var swapped = false;
    var leftOut = false;
    try {
      var doc = await _printStyleDoc();
      // without a connection the snapshot would wait for web tiles until it times out: print what is on the phone
      final hosts = onlineHosts(doc);
      if (hosts.isNotEmpty && !await hostReachable(hosts.first)) {
        doc = withoutOnlineSources(doc);
        leftOut = true;
      }
      final swap = _styleSwap = Completer<void>();
      _ready = false;
      swapped = true;
      await c.setStyle(jsonEncode(doc));
      await swap.future.timeout(const Duration(seconds: 20));
      await c.moveCamera(CameraUpdate.newCameraPosition(CameraPosition(target: cam.target, zoom: plan.zoom)));
      png = await c.takeSnapshot(width: plan.width, height: plan.height + 2 * logoStrip).timeout(const Duration(seconds: 120));
    } on Object catch (e) {
      error = e;
    } finally {
      if (swapped) {
        _styleSwap = null;
        _images.clear();
        _rasterUrl.clear();
        _rasterOpacity.clear();
        _rasterBelow.clear();
        _restoringStyle = true;
        try {
          await c.setStyle(styleString);
          await c.moveCamera(CameraUpdate.newCameraPosition(cam));
        } on Object catch (e) {
          debugPrint('restore style: $e');
        }
      }
    }
    Uint8List? pdf;
    if (png != null && mounted) {
      status.value = tr('Making the PDF…');
      try {
        final jpg = await _jpegInIsolate(png, logoStrip / (plan.height + 2 * logoStrip));
        final settings = ref.read(settingsProvider);
        // a web basemap left out offline is not named in the legend or the credits
        final basemap = leftOut ? null : basemaps.where((x) => x.id == _activeId(settings.basemap)).firstOrNull;
        final shown = ref.read(annotationsVisibleProvider) ? ref.read(annotationsProvider) : const <Annotation>[];
        final tracks = ref.read(tracksProvider).value ?? const <Track>[];
        final visibleTracks = ref.read(visibleTracksProvider);
        pdf = await buildPrintPdf(
          composeSheet(
            layout: layout,
            extent: extent,
            mapImage: jpg,
            title: opts.title,
            basemapName: basemap == null || basemap.kind == BasemapKind.none ? null : basemap.name,
            projectName: manifest?.projectName,
            annotations: shown,
            tracks: tracks.where((t) => visibleTracks.contains(t.id)).length,
            imported: [
              for (final o in widget.overlays)
                if (o.onMap && !ref.read(hiddenOverlaysProvider).contains(o.id)) (o.name, o.kind == OverlayKind.vector ? o.color : ''),
            ],
            intel: ref.read(intelProvider),
            attribution: _attributionText(basemap, drawnOnly: true),
            now: DateTime.now(),
            logo: await _printLogo(),
            utmGrid: opts.utmGrid,
          ),
        );
      } on Object catch (e) {
        error = e;
      }
    }
    if (nav.canPop()) nav.pop();
    status.dispose();
    _printing = false;
    if (!mounted) return;
    if (pdf == null) {
      messenger.showSnackBar(SnackBar(content: Text(trf('The map could not be printed: {reason}', {'reason': '${error ?? tr('no picture')}'}))));
      return;
    }
    final name = printFileName(opts.title, DateTime.now());
    try {
      final saved = await FilePicker.saveFile(fileName: name, bytes: pdf, mimeType: 'application/pdf', dialogTitle: name);
      if (saved != null) {
        messenger.showSnackBar(
          SnackBar(
          duration: Duration(seconds: leftOut ? 8 : 4),
            content: Text(
              trf('Saved {name}', {'name': name}) +
                  (leftOut ? tr(' · no internet: online basemaps and layers were left out, your data and offline maps are printed') : ''),
            ),
          ),
        );
      }
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(trf('The map could not be printed: {reason}', {'reason': '$e'}))));
    }
  }

  // ------------------------------------------------------------------ WMP point symbols

  Future<Uint8List?> _wmpMarkerPng(MarkerImage img) async {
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
            Offset(c + (i.isEven ? r : r * 0.45) * math.sin(i * math.pi / 5), c - (i.isEven ? r : r * 0.45) * math.cos(i * math.pi / 5)),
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
}

// ==================================================================== small widgets

class _CoordChip extends StatelessWidget {
  const _CoordChip({required this.camera, required this.format, required this.onToggle});
  final ValueNotifier<CameraState> camera;
  final String format; // dd | dms | utm
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ValueListenableBuilder<CameraState>(
      valueListenable: camera,
      builder: (context, c, _) {
        final dms = format == 'dms';
        final text = format == 'utm' ? lonLatToUtm(c.lon, c.lat).format() : '${formatCoord(c.lat, true, dms)}  ${formatCoord(c.lon, false, dms)}';
        return Material(
          color: s.surface.withValues(alpha: 0.96),
          elevation: 1,
          shadowColor: Colors.black.withValues(alpha: 0.25),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Tok.rSmall + 2),
            side: BorderSide(color: s.outlineVariant),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Tok.rSmall + 2),
            onTap: onToggle,
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: format == 'dd' ? '${c.lat.toStringAsFixed(6)}, ${c.lon.toStringAsFixed(6)}' : text));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Centre coordinate copied'))));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: [ui.FontFeature.tabularFigures()]),
                  ),
                  Text(
                    '${format.toUpperCase()} · WGS84 · z${c.zoom.toStringAsFixed(1)}',
                    style: TextStyle(fontSize: 10, color: s.onSurfaceVariant, fontFeatures: const [ui.FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8, bottom: 2, left: 60),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(4)),
        child: Text(
          'ⓘ $text',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 10, color: Color(0xFF333333)),
        ),
      ),
    ),
  );
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.onMark,
    required this.onMarkLong,
    required this.onMeasure,
    required this.onDraw,
    required this.onTrack,
    required this.onRoute,
    required this.recording,
    required this.enabled,
  });
  final VoidCallback onMark, onMarkLong, onMeasure, onDraw, onTrack, onRoute;
  final bool recording;
  final bool Function(String tool) enabled; // tools switched off in Settings are not shown

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    Widget item(IconData icon, String label, VoidCallback onTap, {Color? color, VoidCallback? onLongPress}) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: color ?? s.onSurface),
              const SizedBox(height: 3),
              Text(
                tr(label),
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: s.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
    if (!kAllTools.any(enabled) && !recording) return const SizedBox(height: 10);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
      child: Material(
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.3),
        color: s.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tok.r + 2),
          side: BorderSide(color: s.outlineVariant),
        ),
        child: Row(
          children: [
            if (enabled('mark')) item(Icons.add_location_alt_outlined, 'Mark', onMark, onLongPress: onMarkLong),
            if (enabled('measure')) item(Icons.straighten, 'Measure', onMeasure),
            if (enabled('draw')) item(Icons.draw_outlined, 'Draw', onDraw),
            // an active recording always keeps its button, even if the tool was switched off meanwhile
            if (enabled('track') || recording)
              item(recording ? Icons.fiber_manual_record : Icons.route_outlined, 'Track', onTrack, color: recording ? const Color(0xFFD81B60) : null),
            if (enabled('route')) item(Icons.directions_outlined, 'Route', onRoute),
          ],
        ),
      ),
    );
  }
}

class _ToolPanel extends StatelessWidget {
  const _ToolPanel({required this.tool, required this.onAdd, required this.onMove, required this.onFinish, required this.onClose});
  final ToolController tool;
  final VoidCallback onAdd, onMove, onFinish, onClose;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final sel = tool.selected != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
      child: Material(
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.3),
        color: s.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tok.r + 2),
          side: BorderSide(color: s.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: Text(tool.editing != null ? 'Edit shape · ${tool.editing!.displayName}' : tool.mode.title, style: t.titleSmall)),
                  IconButton(tooltip: tr('Close'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: onClose),
                ],
              ),
              Text(sel ? 'Point ${tool.selected! + 1} selected — move the map, then "Move here"' : tool.summary, style: t.bodyMedium),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (sel) ...[
                      FilledButton.icon(onPressed: onMove, icon: const Icon(Icons.open_with, size: 18), label: Text(tr('Move here'))),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: tool.deleteSelected,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(tr('Delete point')),
                      ),
                      const SizedBox(width: 6),
                      TextButton(onPressed: () => tool.select(null), child: Text(tr('Deselect'))),
                    ] else ...[
                      FilledButton.tonalIcon(onPressed: onAdd, icon: const Icon(Icons.add_circle_outline, size: 18), label: Text(tr('Add point'))),
                      const SizedBox(width: 6),
                      IconButton(tooltip: tr('Undo'), onPressed: tool.canUndo ? tool.undo : null, icon: const Icon(Icons.undo)),
                      IconButton(
                        tooltip: tr('Clear'),
                        onPressed: tool.points.isEmpty ? null : tool.clear,
                        icon: const Icon(Icons.delete_sweep_outlined),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.icon(
                        onPressed: tool.canFinish ? onFinish : null,
                        icon: const Icon(Icons.check, size: 18),
                        label: Text(tool.editing != null ? 'Save' : (tool.mode.isMeasure ? 'Finish' : 'Save')),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// JPEG keeps the PDF small (a PNG of a satellite basemap is several times bigger).
/// JPEG of [png] without the strips of [cut] (fraction of the height) at the top and bottom.
Uint8List _pngToJpeg(Uint8List png, double cut) {
  final pic = img.decodePng(png);
  if (pic == null) throw const FormatException('map picture unreadable');
  final strip = (pic.height * cut).round();
  final framed = img.copyCrop(pic, x: 0, y: strip, width: pic.width, height: pic.height - 2 * strip);
  return Uint8List.fromList(img.encodeJpg(framed, quality: 88));
}

// top-level, so the isolate gets only the picture (a closure inside the state would capture it)
Future<Uint8List> _jpegInIsolate(Uint8List png, double cut) => Isolate.run(() => _pngToJpeg(png, cut));
