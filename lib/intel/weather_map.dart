/// Weather map: radar, satellite clouds, wind, temperature, rain in the next 24 hours, thunderstorm
/// potential and waves on an interactive map, each with a small colour legend. Tap the map for the value.
///
/// Sources (free, no key): RainViewer radar mosaic, NASA GIBS Himawari infrared (clouds, ~10 min),
/// Open-Meteo forecast and marine models for the gridded layers (ECMWF, DWD ICON, NOAA GFS; MeteoFrance
/// and ECMWF WAM for waves). Gridded layers are model values for the area on screen, sampled on a grid
/// and smoothed between points: forecasts, not measurements.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:maplibre_gl/maplibre_gl.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../gps/location.dart';
import 'connectors/rain.dart' show gibsTime;
import 'http_cache.dart';
import 'intel_controller.dart';

const _basemap = 'https://tiles.openfreemap.org/styles/positron';
const _labels = 'waterway_line_label'; // first label layer of the Positron style
const _gridSrc = 'wx-grid', _gridLayer = 'wx-grid-layer', _arrowSrc = 'wx-arrows', _arrowLayer = 'wx-arrows-layer';

/// One colour stop of a legend: value and ARGB colour.
typedef Stop = (double, int);

enum WxLayer {
  radar('Radar', Icons.radar, '', 'RainViewer radar mosaic'),
  clouds('Clouds', Icons.cloud_outlined, '', 'NASA GIBS · Himawari infrared'),
  wind('Wind', Icons.air, 'km/h', 'Open-Meteo models'),
  temp('Temperature', Icons.thermostat, '°C', 'Open-Meteo models'),
  rain('Rain 24 h', Icons.water_drop_outlined, 'mm', 'Open-Meteo models'),
  thunder('Thunderstorms', Icons.thunderstorm_outlined, 'J/kg', 'Open-Meteo models (CAPE)'),
  waves('Waves', Icons.waves, 'm', 'Open-Meteo marine models');

  const WxLayer(this.label, this.icon, this.unit, this.source);
  final String label, unit, source;
  final IconData icon;

  bool get gridded => index >= WxLayer.wind.index;
  bool get arrows => this == WxLayer.wind || this == WxLayer.waves;

  List<Stop> get ramp => switch (this) {
        WxLayer.radar => const [(0, 0xFF9BE0F0), (1, 0xFF33A7D8), (2, 0xFF1F6FB8), (3, 0xFFF2D21B), (4, 0xFFE8461E), (5, 0xFFB0127A)],
        WxLayer.clouds => const [(0, 0xFF2C3440), (1, 0xFF8892A0), (2, 0xFFFFFFFF)],
        WxLayer.wind => const [(0, 0xFF3B5BA9), (10, 0xFF3FA0C9), (20, 0xFF52C08A), (30, 0xFFC8D44B), (45, 0xFFF2A93B), (60, 0xFFE5533D), (80, 0xFFA23D8A)],
        WxLayer.temp => const [(15, 0xFF3B6FB6), (20, 0xFF4FB3C9), (24, 0xFF7CCB7A), (28, 0xFFF2D15C), (31, 0xFFF29A3B), (34, 0xFFE0533D), (38, 0xFF9E2A4F)],
        WxLayer.rain => const [(0.5, 0x00A6D8F0), (2, 0xFFA6D8F0), (5, 0xFF5AB4E5), (10, 0xFF2E86D1), (25, 0xFF2453A6), (50, 0xFF6A3FA8), (100, 0xFFB0307A)],
        WxLayer.thunder => const [(100, 0x00FFF1A8), (500, 0xFFFFF1A8), (1000, 0xFFFFC94D), (2000, 0xFFFF8A3D), (3000, 0xFFE5443A), (4000, 0xFFA42A6B)],
        WxLayer.waves => const [(0, 0xFFBFE6F2), (0.5, 0xFF6CC3E0), (1, 0xFF2E86C1), (1.5, 0xFF2B5DA8), (2.5, 0xFF6A3FA8), (4, 0xFFB0307A)],
      };

  /// Words under the legend bar when the numbers alone say little.
  (String, String)? get ends => switch (this) {
        WxLayer.radar => ('Light', 'Heavy'),
        WxLayer.clouds => ('Clear / low', 'High storm tops'),
        WxLayer.thunder => ('Calm', 'Strong storms possible'),
        _ => null,
      };
}

/// Colour for [v] on [ramp], blended between stops; below the first stop transparent for ramps that
/// start transparent, otherwise the first colour.
int rampColor(List<Stop> ramp, double v) {
  if (v <= ramp.first.$1) return ramp.first.$2;
  for (var i = 1; i < ramp.length; i++) {
    final (v1, c1) = ramp[i];
    if (v <= v1) {
      final (v0, c0) = ramp[i - 1];
      final f = (v - v0) / (v1 - v0);
      return Color.lerp(Color(c0), Color(c1), f)!.toARGB32();
    }
  }
  return ramp.last.$2;
}

/// [nx] × [ny] points over a box (west, south, east, north), row by row from the north.
List<(double, double)> gridPoints(double w, double s, double e, double n, int nx, int ny) => [
      for (var j = 0; j < ny; j++)
        for (var i = 0; i < nx; i++) (w + (e - w) * i / (nx - 1), n - (n - s) * j / (ny - 1)),
    ];

/// One sampled point: the value for the colour and, for wind and waves, the direction it comes from.
typedef Sample = ({double lon, double lat, double? value, double? from});

class WeatherMapScreen extends ConsumerStatefulWidget {
  const WeatherMapScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WeatherMapScreen()));

  @override
  ConsumerState<WeatherMapScreen> createState() => _WeatherMapScreenState();
}

class _WeatherMapScreenState extends ConsumerState<WeatherMapScreen> {
  MapLibreMapController? _map;
  bool _styled = false;
  WxLayer _layer = WxLayer.radar;
  List<Sample> _samples = const [];
  String? _status; // loading or error text
  String _time = ''; // when the shown picture is for
  Sample? _picked;
  // radar frames, oldest first, and the one shown
  List<(int, String)> _frames = const [];
  int _frame = 0;
  bool _playing = true;
  Timer? _timer;
  int _req = 0;

  static const _nx = 11, _ny = 13;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<HttpCache> get _cache => ref.read(intelProvider.notifier).weatherCache();

  Future<void> _onStyle() async {
    _styled = true;
    final c = _map!;
    await c.addImage('wx-arrow', await _arrowPng());
    await _show(_layer);
  }

  /// Removes what the previous layer drew.
  Future<void> _clear() async {
    final c = _map!;
    _timer?.cancel();
    for (final id in [_arrowLayer, _gridLayer, 'wx-clouds-layer', for (var i = 0; i < _frames.length; i++) 'wx-radar-$i-layer']) {
      try {
        await c.removeLayer(id);
      } on Object {
        // not on the map
      }
    }
    for (final id in [_arrowSrc, _gridSrc, 'wx-clouds', for (var i = 0; i < _frames.length; i++) 'wx-radar-$i']) {
      try {
        await c.removeSource(id);
      } on Object {
        // not on the map
      }
    }
  }

  Future<void> _show(WxLayer l) async {
    if (!_styled) return;
    final req = ++_req;
    setState(() {
      _layer = l;
      _picked = null;
      _status = tr('Loading…');
    });
    await _clear();
    final c = _map!;
    try {
      switch (l) {
        case WxLayer.radar:
          final cache = await _cache;
          final body = await cache.get('https://api.rainviewer.com/public/weather-maps.json', maxAge: const Duration(minutes: 5));
          final j = jsonDecode(body.text) as Map<String, dynamic>;
          final host = '${j['host']}';
          final past = ((j['radar'] as Map)['past'] as List).cast<Map>();
          final frames = [for (final f in past.skip(math.max(0, past.length - 8))) ((f['time'] as num).toInt(), '$host${f['path']}/256/{z}/{x}/{y}/2/1_1.png')];
          if (req != _req) return;
          _frames = frames;
          for (final (i, (_, url)) in frames.indexed) {
            await c.addSource('wx-radar-$i', RasterSourceProperties(tiles: [url], tileSize: 256, maxzoom: 7, attribution: 'RainViewer'));
            await c.addRasterLayer('wx-radar-$i', 'wx-radar-$i-layer', RasterLayerProperties(rasterOpacity: i == frames.length - 1 ? 0.8 : 0, rasterFadeDuration: 0), belowLayerId: _labels);
          }
          _frame = frames.length - 1;
          _setFrameTime();
          _timer = Timer.periodic(const Duration(milliseconds: 650), (_) => _playing ? _step(1) : null);
        case WxLayer.clouds:
          // Himawari pictures arrive with about half an hour delay; 10-minute steps
          final t = DateTime.now().toUtc().subtract(const Duration(minutes: 40));
          final at = DateTime.utc(t.year, t.month, t.day, t.hour, t.minute - t.minute % 10);
          await c.addSource('wx-clouds', RasterSourceProperties(
            tiles: ['https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/Himawari_AHI_Band13_Clean_Infrared/default/${gibsTime(at)}/GoogleMapsCompatible_Level6/{z}/{y}/{x}.png'],
            tileSize: 256,
            maxzoom: 6,
            attribution: 'NASA GIBS / JMA Himawari',
          ));
          await c.addRasterLayer('wx-clouds', 'wx-clouds-layer', const RasterLayerProperties(rasterOpacity: 0.75, rasterFadeDuration: 0), belowLayerId: _labels);
          _time = trf('Satellite picture {time}', {'time': _hhmm(at.toLocal())});
        default:
          await _loadGrid(l, req);
      }
      if (req == _req && mounted) setState(() => _status = null);
    } on Object {
      if (req == _req && mounted) setState(() => _status = tr('The weather service did not answer. Check your internet and try again.'));
    }
  }

  void _setFrameTime() {
    if (_frames.isEmpty) return;
    final t = DateTime.fromMillisecondsSinceEpoch(_frames[_frame].$1 * 1000);
    _time = trf('Radar {time}', {'time': _hhmm(t)});
  }

  Future<void> _step(int d) async {
    if (_frames.isEmpty || !mounted) return;
    final old = _frame;
    _frame = (_frame + d) % _frames.length;
    await _map?.setLayerProperties('wx-radar-$old-layer', const RasterLayerProperties(rasterOpacity: 0));
    await _map?.setLayerProperties('wx-radar-$_frame-layer', const RasterLayerProperties(rasterOpacity: 0.8));
    if (mounted) setState(_setFrameTime);
  }

  /// Samples the forecast on a grid over the screen, draws it smoothed, and arrows for wind and waves.
  Future<void> _loadGrid(WxLayer l, int req) async {
    final c = _map!;
    final b = await c.getVisibleRegion();
    final pts = gridPoints(b.southwest.longitude, b.southwest.latitude, b.northeast.longitude, b.northeast.latitude, _nx, _ny);
    String list(Iterable<double> v) => v.map((x) => x.toStringAsFixed(2)).join(',');
    final lats = list(pts.map((p) => p.$2)), lons = list(pts.map((p) => p.$1));
    final url = switch (l) {
      WxLayer.waves => 'https://marine-api.open-meteo.com/v1/marine?latitude=$lats&longitude=$lons&current=wave_height,wave_direction&timezone=auto',
      WxLayer.rain => 'https://api.open-meteo.com/v1/forecast?latitude=$lats&longitude=$lons&hourly=precipitation&forecast_hours=24&timezone=auto',
      _ => 'https://api.open-meteo.com/v1/forecast?latitude=$lats&longitude=$lons&current=temperature_2m,wind_speed_10m,wind_direction_10m,cape&wind_speed_unit=kmh&timezone=auto',
    };
    final body = await (await _cache).get(url, maxAge: const Duration(minutes: 30));
    if (req != _req) return;
    final list0 = jsonDecode(body.text);
    final items = (list0 is List ? list0 : [list0]).cast<Map<String, dynamic>>();
    double? n(Object? v) => (v as num?)?.toDouble();
    final samples = <Sample>[];
    String? time;
    for (final (i, it) in items.indexed) {
      final cur = (it['current'] as Map?)?.cast<String, dynamic>();
      time ??= cur?['time'] as String?;
      final value = switch (l) {
        WxLayer.wind => n(cur?['wind_speed_10m']),
        WxLayer.temp => n(cur?['temperature_2m']),
        WxLayer.thunder => n(cur?['cape']),
        WxLayer.waves => n(cur?['wave_height']),
        _ => () {
            final p = ((it['hourly'] as Map?)?['precipitation'] as List?)?.whereType<num>();
            return p == null || p.isEmpty ? null : p.fold<double>(0, (a, x) => a + x);
          }(),
      };
      final from = l == WxLayer.wind ? n(cur?['wind_direction_10m']) : l == WxLayer.waves ? n(cur?['wave_direction']) : null;
      samples.add((lon: pts[i].$1, lat: pts[i].$2, value: value, from: from));
    }
    _samples = samples;
    _time = l == WxLayer.rain ? tr('Total for the next 24 hours') : (time == null ? '' : trf('Model value for {time}', {'time': time.substring(11, 16)}));
    final png = _gridPng(samples, l.ramp);
    final quad = LatLngQuad(
      topLeft: LatLng(b.northeast.latitude, b.southwest.longitude),
      topRight: LatLng(b.northeast.latitude, b.northeast.longitude),
      bottomRight: LatLng(b.southwest.latitude, b.northeast.longitude),
      bottomLeft: LatLng(b.southwest.latitude, b.southwest.longitude),
    );
    await c.addImageSource(_gridSrc, png, quad);
    // under the place names, so they stay readable
    await c.addImageLayerBelow(_gridLayer, _gridSrc, _labels);
    await c.setLayerProperties(_gridLayer, const RasterLayerProperties(rasterOpacity: 0.62, rasterFadeDuration: 0));
    if (l.arrows) {
      await c.addGeoJsonSource(_arrowSrc, {
        'type': 'FeatureCollection',
        'features': [
          for (final s in samples)
            if (s.from != null && s.value != null)
              {
                'type': 'Feature',
                'geometry': {'type': 'Point', 'coordinates': [s.lon, s.lat]},
                'properties': {'rot': (s.from! + 180) % 360, 'v': s.value}, // arrow points where it goes
              },
        ],
      });
      await c.addSymbolLayer(
        _arrowSrc,
        _arrowLayer,
        SymbolLayerProperties(
          iconImage: 'wx-arrow',
          iconRotate: [Expressions.get, 'rot'],
          iconRotationAlignment: 'map',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          iconSize: [Expressions.interpolate, ['linear'], [Expressions.get, 'v'], 0, 0.9, l == WxLayer.waves ? 3 : 60, 1.5],
        ),
      );
    }
  }

  /// The grid as a smooth picture: values blended between points, no colour where there is no value.
  Uint8List _gridPng(List<Sample> s, List<Stop> ramp) {
    const w = 220, h = 260;
    final out = img.Image(width: w, height: h, numChannels: 4);
    double? at(int i, int j) => s[j * _nx + i].value;
    for (var y = 0; y < h; y++) {
      final gy = y / (h - 1) * (_ny - 1);
      final j0 = gy.floor().clamp(0, _ny - 2), fy = gy - j0;
      for (var x = 0; x < w; x++) {
        final gx = x / (w - 1) * (_nx - 1);
        final i0 = gx.floor().clamp(0, _nx - 2), fx = gx - i0;
        final q = [at(i0, j0), at(i0 + 1, j0), at(i0, j0 + 1), at(i0 + 1, j0 + 1)];
        double? v;
        if (q.every((e) => e != null)) {
          v = q[0]! * (1 - fx) * (1 - fy) + q[1]! * fx * (1 - fy) + q[2]! * (1 - fx) * fy + q[3]! * fx * fy;
        } else {
          v = q[(fx < 0.5 ? 0 : 1) + (fy < 0.5 ? 0 : 2)]; // edge of the sea (waves): nearest point only
        }
        if (v == null) continue;
        final c = rampColor(ramp, v);
        out.setPixelRgba(x, y, (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, (c >> 24) & 0xFF);
      }
    }
    return img.encodePng(out);
  }

  /// A white arrow with a dark edge, pointing up (rotated on the map).
  Future<Uint8List> _arrowPng() async {
    const size = 48.0;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final path = Path()
      ..moveTo(size / 2, 4)
      ..lineTo(size * 0.78, size * 0.46)
      ..lineTo(size * 0.58, size * 0.46)
      ..lineTo(size * 0.58, size - 6)
      ..lineTo(size * 0.42, size - 6)
      ..lineTo(size * 0.42, size * 0.46)
      ..lineTo(size * 0.22, size * 0.46)
      ..close();
    c.drawPath(path, Paint()..color = const Color(0xCC1F2933)..style = PaintingStyle.stroke..strokeWidth = 4..strokeJoin = StrokeJoin.round);
    c.drawPath(path, Paint()..color = Colors.white);
    final image = await rec.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  void _onTap(math.Point<double> _, LatLng ll) {
    if (!_layer.gridded || _samples.isEmpty) return;
    Sample? best;
    var d = double.infinity;
    for (final s in _samples) {
      final dd = math.pow(s.lon - ll.longitude, 2) + math.pow(s.lat - ll.latitude, 2);
      if (dd < d) {
        d = dd.toDouble();
        best = s;
      }
    }
    setState(() => _picked = best);
  }

  String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final pos = ref.read(locationProvider).position;
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: Stack(children: [
        MapLibreMap(
          styleString: _basemap,
          initialCameraPosition: CameraPosition(target: LatLng(pos?.latitude ?? 0.13, pos?.longitude ?? 117.47), zoom: 5.5),
          onMapCreated: (m) => _map = m,
          onStyleLoadedCallback: _onStyle,
          onMapClick: _onTap,
          onCameraIdle: () {
            // gridded layers follow the area on screen
            if (_layer.gridded && _styled) _show(_layer);
          },
          compassEnabled: false,
          attributionEnabled: false,
          myLocationEnabled: false,
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(children: [
              IconButton.filledTonal(tooltip: tr('Back'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final l in WxLayer.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: Icon(l.icon, size: 18),
                          label: Text(tr(l.label)),
                          selected: _layer == l,
                          onSelected: (_) => _show(l),
                        ),
                      ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 16,
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_picked != null) _valueCard(_picked!, t, c),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                decoration: BoxDecoration(color: c.surface.withValues(alpha: 0.94), borderRadius: BorderRadius.circular(18), border: Border.all(color: c.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(_layer.icon, size: 18, color: c.accent),
                    const SizedBox(width: 6),
                    Text(tr(_layer.label), style: t.titleSmall),
                    if (_layer.unit.isNotEmpty) Text('  ${_layer.unit}', style: t.bodySmall?.copyWith(color: c.text2)),
                    const Spacer(),
                    if (_status != null) Flexible(child: Text(_status!, style: t.bodySmall?.copyWith(color: c.text2), maxLines: 2, overflow: TextOverflow.ellipsis)),
                    if (_layer == WxLayer.radar && _status == null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: _playing ? tr('Pause') : tr('Play'),
                        onPressed: () => setState(() => _playing = !_playing),
                        icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                      ),
                  ]),
                  const SizedBox(height: 6),
                  _Legend(layer: _layer),
                  const SizedBox(height: 6),
                  Text([if (_time.isNotEmpty) _time, _layer.source, if (_layer.gridded) tr('Forecast, not a measurement · tap the map for a value')].join(' · '),
                      style: t.labelSmall?.copyWith(color: c.text2)),
                  Text('© OpenFreeMap © OpenMapTiles © OpenStreetMap', style: t.labelSmall?.copyWith(color: c.text2, fontSize: 9)),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _valueCard(Sample s, TextTheme t, WanoColors c) {
    const names = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    String compass(double deg) => names[((deg % 360) / 45).round() % 8];
    final v = s.value;
    final text = v == null
        ? tr('No value here (waves are only at sea)')
        : switch (_layer) {
            WxLayer.wind => trf('{v} km/h from {from}, blowing towards {to}', {'v': v.toStringAsFixed(0), 'from': compass(s.from ?? 0), 'to': compass((s.from ?? 0) + 180)}),
            WxLayer.waves => trf('{v} m waves from {from}', {'v': v.toStringAsFixed(1), 'from': compass(s.from ?? 0)}),
            WxLayer.temp => '${v.toStringAsFixed(1)} °C',
            WxLayer.rain => trf('{v} mm in the next 24 hours', {'v': v.toStringAsFixed(1)}),
            _ => trf('CAPE {v} J/kg: {meaning}', {
                'v': v.toStringAsFixed(0),
                'meaning': tr(v < 500 ? 'storms unlikely' : v < 1500 ? 'storms possible' : v < 2500 ? 'strong storms possible' : 'severe storms possible'),
              }),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: kForest.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(_layer.icon, color: kHarvest, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
        Text('${s.lat.toStringAsFixed(2)}, ${s.lon.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ]),
    );
  }
}

/// A thin gradient bar with values (or words) under it.
class _Legend extends StatelessWidget {
  const _Legend({required this.layer});
  final WxLayer layer;

  @override
  Widget build(BuildContext context) {
    final ramp = layer.ramp;
    final style = Theme.of(context).textTheme.labelSmall;
    String num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 8,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          gradient: LinearGradient(colors: [for (final (_, c) in ramp) Color(c | 0xFF000000)]),
        ),
      ),
      const SizedBox(height: 3),
      if (layer.ends case (final a, final b))
        Row(children: [Text(tr(a), style: style), const Spacer(), Text(tr(b), style: style)])
      else
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final (v, _) in ramp) Text(num(v), style: style)]),
    ]);
  }
}
