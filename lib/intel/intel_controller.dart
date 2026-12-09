import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'catalog.dart';
import 'connectors/air.dart';
import 'connectors/chirps.dart';
import 'connectors/gov_maps.dart';
import 'connectors/firms.dart';
import 'connectors/landcover.dart';
import 'connectors/water.dart';
import 'connectors/rain.dart';
import 'connectors/weather.dart';
import 'dataset.dart';
import 'http_cache.dart';

class IntelState {
  const IntelState({
    this.active = const {},
    this.favorites = const {},
    this.window = TimeWindow.h24,
    this.areaId = 'kalimantan',
    this.opacity = const {},
    this.results = const {},
    this.options = const {},
  });

  final Set<String> active, favorites;
  final TimeWindow window;
  final String areaId;
  final Map<String, double> opacity;
  final Map<String, LayerResult> results;
  final Map<String, String> options; // per-dataset choices, e.g. 'landcover.year'

  AreaOfInterest get area => AreaOfInterest.byId(areaId);
  double opacityOf(String id) => opacity[id] ?? 0.9;
  LayerResult resultOf(String id) => results[id] ?? LayerResult.idle;

  IntelState copyWith({
    Set<String>? active,
    Set<String>? favorites,
    TimeWindow? window,
    String? areaId,
    Map<String, double>? opacity,
    Map<String, LayerResult>? results,
    Map<String, String>? options,
  }) =>
      IntelState(
        active: active ?? this.active,
        favorites: favorites ?? this.favorites,
        window: window ?? this.window,
        areaId: areaId ?? this.areaId,
        opacity: opacity ?? this.opacity,
        results: results ?? this.results,
        options: options ?? this.options,
      );

  Map<String, Object?> toJson() => {
        'active': active.toList(),
        'favorites': favorites.toList(),
        'window': window.name,
        'area': areaId,
        'opacity': opacity,
        'options': options,
      };

  static IntelState fromJson(Map<String, dynamic> j) => IntelState(
        active: {for (final v in (j['active'] as List? ?? const [])) '$v'},
        favorites: {for (final v in (j['favorites'] as List? ?? const [])) '$v'},
        window: TimeWindow.values.where((w) => w.name == j['window']).firstOrNull ?? TimeWindow.h24,
        areaId: j['area'] as String? ?? 'kalimantan',
        opacity: {for (final e in ((j['opacity'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toDouble()},
        options: {for (final e in ((j['options'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
      );
}

/// Active intelligence layers, their latest results and the shared time window / area.
/// Only active overlays are fetched; a newer request cancels an older one; results are cached on
/// disk by [HttpCache]. Nothing runs while the app is in the background.
class IntelController extends Notifier<IntelState> {
  File? _prefs;
  HttpCache? _cache;
  final _cacheReady = Completer<HttpCache>(); // the Weather tab can ask before _load has finished
  final _connectors = <String, Connector>{};
  final _generation = <String, int>{};
  Timer? _timer;
  AppLifecycleListener? _life;

  @override
  IntelState build() {
    _life = AppLifecycleListener(onHide: _stopTimer, onShow: () {
      _startTimer();
      refreshAll();
    });
    ref.onDispose(() {
      _stopTimer();
      _life?.dispose();
    });
    _load();
    return const IntelState();
  }

  Future<void> _load() async {
    final support = await getApplicationSupportDirectory();
    final cacheDir = await getApplicationCacheDirectory();
    _cache = HttpCache(p.join(cacheDir.path, 'intel'));
    if (!_cacheReady.isCompleted) _cacheReady.complete(_cache);
    _connectors['firms'] = FirmsConnector(_cache!);
    _connectors['rain'] = RainConnector(_cache!);
    _connectors['landcover'] = LandCoverConnector();
    _connectors['chirps'] = ChirpsConnector(_cache!);
    for (final w in waterLayers) {
      _connectors[w.id] = WaterConnector(w);
    }
    for (final g in govLayers) {
      _connectors[g.id] = GovConnector(g);
    }
    _prefs = File(p.join(support.path, 'intel.json'));
    if (_prefs!.existsSync()) {
      try {
        state = IntelState.fromJson(jsonDecode(_prefs!.readAsStringSync()) as Map<String, dynamic>);
      } on FormatException {
        // damaged file: defaults
      }
    }
    _startTimer();
    refreshAll();
  }

  void _save() => _prefs?.writeAsStringSync(jsonEncode(state.toJson()));

  void _startTimer() {
    _timer?.cancel();
    // The cache decides whether anything is downloaded (20 min for FIRMS); this only wakes it up.
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => refreshAll());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  bool isOverlay(String id) => _connectors.containsKey(id) || overlayDatasets.any((d) => d.id == id);

  void setActive(String id, bool on) {
    final a = {...state.active};
    on ? a.add(id) : a.remove(id);
    final results = {...state.results};
    if (!on) {
      results.remove(id);
      _generation[id] = (_generation[id] ?? 0) + 1; // cancels a running fetch
    }
    state = state.copyWith(active: a, results: results);
    _save();
    if (on) refresh(id);
  }

  void toggleFavorite(String id) {
    final f = {...state.favorites};
    f.contains(id) ? f.remove(id) : f.add(id);
    state = state.copyWith(favorites: f);
    _save();
  }

  void setOpacity(String id, double v) {
    state = state.copyWith(opacity: {...state.opacity, id: v});
    _save();
  }

  /// A dataset choice (e.g. the land cover year); the dataset is redrawn when it is on.
  void setOption(String datasetId, String key, String value) {
    if (state.options[key] == value) return;
    state = state.copyWith(options: {...state.options, key: value});
    _save();
    if (state.active.contains(datasetId)) refresh(datasetId);
  }

  /// Forecast for one place (not a map layer). Uses the same disk cache as the layers.
  Future<WeatherForecast> weatherAt(double lon, double lat, {bool force = false}) async {
    final c = _cache ?? await _cacheReady.future;
    return fetchWeather(c, lon, lat, force: force);
  }

  /// The shared download cache, once the app has set it up.
  Future<HttpCache> weatherCache() async => _cache ?? await _cacheReady.future;

  Future<AirQuality> airAt(double lon, double lat, {bool force = false}) async {
    final c = _cache ?? await _cacheReady.future;
    return fetchAir(c, lon, lat, force: force);
  }

  void setWindow(TimeWindow w) {
    if (w == state.window) return;
    state = state.copyWith(window: w);
    _save();
    refreshAll();
  }

  void setArea(String areaId) {
    if (areaId == state.areaId) return;
    state = state.copyWith(areaId: areaId);
    _save();
    refreshAll();
  }

  void refreshAll({bool force = false}) {
    for (final id in state.active) {
      if (_connectors.containsKey(id)) refresh(id, force: force);
    }
  }

  Future<void> refresh(String id, {bool force = false}) async {
    final c = _connectors[id];
    if (c == null) return;
    final gen = (_generation[id] ?? 0) + 1;
    _generation[id] = gen;
    bool cancelled() => _generation[id] != gen || !state.active.contains(id);
    final previous = state.resultOf(id);
    // keep showing the previous points while loading (no flicker); the status says "loading"
    _setResult(id, LayerResult(status: FetchStatus.loading, features: previous.features, fetchedAt: previous.fetchedAt,
        tiles: previous.tiles, validTime: previous.validTime, image: previous.image, grid: previous.grid));
    LayerResult r;
    try {
      r = await c.fetch(area: state.area, window: state.window, isCancelled: cancelled, force: force, options: state.options);
    } on ConnectorException catch (e) {
      r = LayerResult(status: FetchStatus.error, message: e.message);
    } catch (e) {
      r = LayerResult(status: FetchStatus.error, message: 'Unexpected error: $e');
    }
    if (cancelled()) return;
    _setResult(id, r);
  }

  void _setResult(String id, LayerResult r) => state = state.copyWith(results: {...state.results, id: r});

  int cacheBytes() => _cache?.sizeBytes() ?? 0;

  void clearCache() => _cache?.clear();
}

final intelProvider = NotifierProvider<IntelController, IntelState>(IntelController.new);
