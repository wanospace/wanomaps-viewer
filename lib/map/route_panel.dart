import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../geo/geodesy.dart';
import '../online/online.dart';
import '../userdata/annotation.dart';
import 'map_target.dart';
import '../app/i18n.dart';

/// Route preview state (online). Start = GPS fix or a point set at the crosshair; destination =
/// the crosshair. The route is drawn on the map with distance, ETA and turn-by-turn steps.
class RouteController extends ChangeNotifier {
  TravelMode mode = TravelMode.walking;
  List<double>? start; // null → use the GPS fix
  List<double>? destination;
  RouteResult? result;
  bool busy = false;
  String? error;

  // navigation: the GPS fix is matched to the route line, distance and time left count down
  bool navigating = false;
  DateTime? navStart;
  double? remaining; // metres left along the route
  double? offRoute; // metres between the fix and the route line
  int _seg = 0;
  List<double> _cum = const [];

  // spoken guidance and automatic rerouting
  bool voice = true;
  void Function(String text)? speaker; // set by the map (phone text-to-speech)
  final _said = <String>{}; // what was already spoken on this route
  double? _lastRemaining;
  String? nextTurn; // the next turn ahead and how far it is, for the panel
  double? nextTurnIn;
  int _offFixes = 0;
  DateTime _lastReroute = DateTime(0);
  static const rerouteAfterFixes = 3, rerouteEvery = Duration(seconds: 20);

  static const arriveMeters = 25.0, offRouteMeters = 50.0;
  bool get arrived => navigating && remaining != null && remaining! <= arriveMeters;
  bool get isOffRoute => navigating && !arrived && (offRoute ?? 0) > offRouteMeters + _offBase;
  // A route found from off the road starts on the nearest road: that gap is not "off the route"
  // (it would reroute again and again). Forgotten once the fix comes close to the line.
  double _offBase = 0;

  /// Time left at the route's own pace (Valhalla's estimate scaled to the distance left).
  Duration? get timeLeft {
    final r = result, m = remaining;
    if (r == null || m == null || r.meters <= 0) return null;
    return Duration(seconds: (r.seconds * m / r.meters).round());
  }

  void toggleVoice() {
    voice = !voice;
    notifyListeners();
  }

  void startNav() {
    if (result == null) return;
    _said.clear();
    _lastRemaining = null;
    _offFixes = 0;
    navigating = true;
    navStart = DateTime.now();
    _seg = 0;
    remaining = result!.meters;
    offRoute = null;
    notifyListeners();
  }

  void stopNav() {
    if (!navigating) return;
    navigating = false;
    navStart = null;
    remaining = offRoute = null;
    notifyListeners();
  }

  void onFix(List<double> lonLat) {
    final r = result;
    if (!navigating || r == null || _cum.length != r.coordinates.length) return;
    // search from just behind the last match, so a route that doubles back is not skipped ahead
    final p = progressOnLine(r.coordinates, _cum, lonLat, from: math.max(0, _seg - 2));
    _seg = p.seg;
    remaining = math.max(0, _cum.last - p.along);
    offRoute = p.off;
    if (p.off < offRouteMeters) _offBase = 0;
    _guide(r, p.along);
    _lastRemaining = remaining;
    _autoReroute(lonLat);
    notifyListeners();
  }

  void _say(String key, String text) {
    if (_said.add(key) && voice) speaker?.call(text);
  }

  /// Speaks the distance left (500, 400 … 100 m), the next turn ahead and the arrival, once each.
  void _guide(RouteResult r, double along) {
    if (arrived) return _say('arrive', tr('You have arrived'));
    if (isOffRoute) return;
    final before = _lastRemaining, left = remaining!;
    if (before != null) {
      for (final t in [500, 400, 300, 200, 100]) {
        if (before > t && left <= t) _say('left$t', trf('{n} metres left', {'n': t}));
      }
    }
    nextTurn = nextTurnIn = null;
    final walking = r.mode == TravelMode.walking;
    final prepare = walking ? 60.0 : 250.0, now = walking ? 15.0 : 40.0;
    for (var i = 0; i < r.steps.length; i++) {
      final turn = turnPhrase(r.steps[i].type);
      final at = r.steps[i].shapeIndex;
      if (turn == null || at >= _cum.length) continue;
      final d = _cum[at] - along;
      if (d < -10) continue; // already passed
      nextTurn = turn;
      nextTurnIn = math.max(0, d);
      if (d <= now) {
        _say('now$i', trf('{turn} now', {'turn': turn}));
      } else if (d <= prepare && !_said.contains('now$i')) {
        _say('pre$i', trf('In {n} metres, {turn}', {'n': (d / 10).round() * 10, 'turn': turn}));
      }
      break; // only the next turn
    }
  }

  /// Like Google Maps: a few fixes in a row away from the line → a new route from here.
  void _autoReroute(List<double> lonLat) {
    _offFixes = isOffRoute ? _offFixes + 1 : 0;
    final to = destination;
    if (_offFixes < rerouteAfterFixes || busy || to == null) return;
    if (DateTime.now().difference(_lastReroute) < rerouteEvery) return;
    _lastReroute = DateTime.now();
    _offFixes = 0;
    if (voice) speaker?.call(tr('Off the route. Finding a new route.'));
    compute(lonLat, to);
  }

  void setMode(TravelMode m) {
    mode = m;
    notifyListeners();
  }

  void setStart(List<double>? p) {
    start = p;
    notifyListeners();
  }

  void clear() {
    navigating = false;
    navStart = null;
    remaining = offRoute = null;
    start = null;
    destination = null;
    result = null;
    error = null;
    busy = false;
    notifyListeners();
  }

  /// Shows [r] (and navigates along it when navigation is on).
  void useRoute(RouteResult r) {
    result = r;
    _cum = cumulativeLengths(r.coordinates);
    _seg = 0;
    _said.clear();
    _lastRemaining = null;
    if (navigating) {
      remaining = r.meters;
      offRoute = null;
    }
  }

  Future<void> compute(List<double> from, List<double> to) async {
    destination = to;
    busy = true;
    error = null;
    notifyListeners();
    try {
      useRoute(await fetchRoute(from, to, mode));
      _offBase = result!.coordinates.isEmpty ? 0 : distance(from, result!.coordinates.first);
    } catch (e) {
      if (!navigating) result = null; // while navigating keep the old route on screen
      error = e is OnlineException ? e.message : tr('No route: check the internet connection.');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Map<String, Object?> features() {
    final r = result;
    return featureCollection([
      if (r != null && r.coordinates.length >= 2)
        {
          'type': 'Feature',
          'properties': {},
          'geometry': {'type': 'LineString', 'coordinates': r.coordinates},
        },
    ]);
  }
}

/// What to say for a Valhalla manoeuvre type; null for "go straight", start and arrival.
String? turnPhrase(int type) => switch (type) {
  10 => tr('turn right'),
  11 => tr('turn sharp right'),
  15 => tr('turn left'),
  14 => tr('turn sharp left'),
  9 || 18 || 20 || 23 => tr('keep right'),
  16 || 19 || 21 || 24 => tr('keep left'),
  12 || 13 => tr('make a U-turn'),
  26 => tr('enter the roundabout'),
  _ => null,
};

/// Metres from the start of [line] to each vertex.
List<double> cumulativeLengths(List<List<double>> line) {
  final out = <double>[0];
  for (var i = 1; i < line.length; i++) {
    out.add(out.last + distance(line[i - 1], line[i]));
  }
  return out;
}

/// Nearest point of [line] to [p]: metres along the line to it, metres off the line, and the
/// segment it lies on. Searches segments from [from] on. Local flat projection: fine for the few
/// hundred metres around a GPS fix.
({double along, double off, int seg}) progressOnLine(List<List<double>> line, List<double> cum, List<double> p, {int from = 0}) {
  final kx = 111320 * math.cos(p[1] * math.pi / 180), ky = 110540.0;
  var best = (along: 0.0, off: double.infinity, seg: from);
  for (var i = from; i < line.length - 1; i++) {
    final ax = (line[i][0] - p[0]) * kx, ay = (line[i][1] - p[1]) * ky;
    final bx = (line[i + 1][0] - p[0]) * kx, by = (line[i + 1][1] - p[1]) * ky;
    final dx = bx - ax, dy = by - ay, len2 = dx * dx + dy * dy;
    final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
    final x = ax + t * dx, y = ay + t * dy;
    final off = math.sqrt(x * x + y * y);
    if (off < best.off) best = (along: cum[i] + t * (cum[i + 1] - cum[i]), off: off, seg: i);
  }
  return best.off.isFinite ? best : (along: 0.0, off: 0.0, seg: from);
}

class RoutePanel extends StatelessWidget {
  const RoutePanel({
    super.key,
    required this.route,
    required this.center,
    required this.gpsFix,
    required this.onStartGps,
    required this.onFit,
    required this.onClose,
  });
  final RouteController route;
  final List<double> Function() center;
  final List<double>? Function() gpsFix;
  final Future<bool> Function() onStartGps;
  final void Function(List<double> bbox) onFit;
  final VoidCallback onClose;

  Future<void> _go(BuildContext context) async {
    var from = route.start ?? gpsFix();
    if (from == null) {
      await onStartGps();
      from = gpsFix();
    }
    if (from == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('No GPS fix yet. Move the crosshair to your start and press "Start here", or wait for GPS.'))));
      }
      return;
    }
    await route.compute(from, center());
    final r = route.result;
    if (r != null) {
      final b = geometryBounds({'type': 'LineString', 'coordinates': r.coordinates});
      if (b != null) onFit(b);
    }
  }

  Future<void> _reroute(BuildContext context) async {
    final from = gpsFix(), to = route.destination;
    if (from == null || to == null) return;
    await route.compute(from, to);
  }

  String _clock(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _navigation(BuildContext context, RouteResult r) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final left = route.timeLeft;
    final waiting = route.offRoute == null;
    final since = route.navStart == null ? Duration.zero : DateTime.now().difference(route.navStart!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(route.arrived ? Icons.flag : Icons.navigation, size: 18, color: s.primary),
            const SizedBox(width: 6),
            Expanded(child: Text(route.arrived ? tr('You have arrived') : tr('Navigating'), style: t.titleSmall)),
            IconButton(
              tooltip: route.voice ? tr('Mute voice') : tr('Voice on'),
              visualDensity: VisualDensity.compact,
              icon: Icon(route.voice ? Icons.volume_up : Icons.volume_off),
              onPressed: route.toggleVoice,
            ),
            IconButton(tooltip: tr('Close'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: onClose),
          ],
        ),
        if (!route.arrived)
          Text('${formatDistance(route.remaining ?? r.meters)} · ${left == null ? '—' : formatDuration(left)}', style: t.headlineSmall),
        Text(
          waiting
              ? tr('Waiting for GPS…')
              : [
                  if (!route.arrived && left != null) trf('Arrive about {t}', {'t': _clock(DateTime.now().add(left))}),
                  trf('{d} on the way', {'d': formatDuration(since)}),
                ].join(' · '),
          style: t.bodyMedium,
        ),
        if (route.nextTurn != null && !route.isOffRoute && !route.arrived)
          Text(trf('Next: {turn} in {m}', {'turn': route.nextTurn, 'm': formatDistance(route.nextTurnIn!)}), style: t.titleSmall),
        if (route.busy)
          Text(tr('Finding a new route…'), style: t.bodyMedium?.copyWith(color: s.primary))
        else if (route.error != null)
          Text(tr(route.error!), style: t.bodyMedium?.copyWith(color: s.error)),
        if (route.isOffRoute)
          Text(trf('Off the route · {m} from the line', {'m': formatDistance(route.offRoute!)}), style: t.bodyMedium?.copyWith(color: s.error)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            FilledButton.tonalIcon(onPressed: route.stopNav, icon: const Icon(Icons.stop, size: 18), label: Text(tr('Stop'))),
            if (route.isOffRoute)
              FilledButton.icon(
                onPressed: route.busy ? null : () => _reroute(context),
                icon: const Icon(Icons.alt_route, size: 18),
                label: Text(tr('Reroute')),
              ),
            OutlinedButton.icon(onPressed: () => _steps(context, r), icon: const Icon(Icons.list, size: 18), label: Text('${r.steps.length} steps')),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final r = route.result;
    if (route.navigating && r != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
        child: Material(
          elevation: 1,
          color: s.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: s.outlineVariant),
          ),
          child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 6, 8), child: _navigation(context, r)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      child: Material(
        elevation: 1,
        color: s.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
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
                  Expanded(child: Text(tr('Route'), style: t.titleSmall)),
                  Icon(Icons.public, size: 14, color: s.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text(tr('Online only'), style: t.labelSmall),
                  IconButton(tooltip: tr('Close'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: onClose),
                ],
              ),
              if (r != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${formatDistance(r.meters)} · ${formatDuration(Duration(seconds: r.seconds.round()))} '
                        '${r.mode == TravelMode.walking ? 'walking' : 'driving'}',
                        style: t.titleMedium,
                      ),
                    ),
                    FilledButton.icon(onPressed: route.startNav, icon: const Icon(Icons.navigation, size: 18), label: Text(tr('Start'))),
                    const SizedBox(width: 8),
                  ],
                )
              else if (route.error != null)
                Text(tr(route.error!), style: t.bodyMedium?.copyWith(color: s.error))
              else
                Text(
                  'Start: ${route.start == null ? 'my location (GPS)' : 'set point'}. '
                  'Put the crosshair on the destination, then press Go.',
                  style: t.bodyMedium,
                ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    SegmentedButton<TravelMode>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [
                        ButtonSegment(value: TravelMode.walking, icon: Icon(Icons.directions_walk, size: 18)),
                        ButtonSegment(value: TravelMode.driving, icon: Icon(Icons.directions_car, size: 18)),
                      ],
                      selected: {route.mode},
                      onSelectionChanged: (v) => route.setMode(v.first),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: () => route.setStart(route.start == null ? center() : null),
                      child: Text(route.start == null ? 'Start here' : 'Start: GPS'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      onPressed: route.busy ? null : () => _go(context),
                      icon: route.busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.directions, size: 18),
                      label: Text(tr('Go')),
                    ),
                    if (r != null) ...[
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: () => _steps(context, r),
                        icon: const Icon(Icons.list, size: 18),
                        label: Text('${r.steps.length} steps'),
                      ),
                      IconButton(tooltip: tr('Clear route'), onPressed: route.clear, icon: const Icon(Icons.delete_sweep_outlined)),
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

  void _steps(BuildContext context, RouteResult r) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (_, sc) => ListView(
        controller: sc,
        children: [
          ListTile(
            title: Text(
              '${formatDistance(r.meters)} · ${formatDuration(Duration(seconds: r.seconds.round()))}',
              style: Theme.of(c).textTheme.titleLarge,
            ),
            subtitle: Text(tr('Valhalla (FOSSGIS) · © OpenStreetMap contributors. Check the route on site — data can be incomplete.')),
          ),
          for (final st in r.steps)
            ListTile(
              dense: true,
              leading: Icon(_icon(st.type)),
              title: Text(st.instruction),
              subtitle: st.meters > 0 ? Text('${formatDistance(st.meters)} · ${formatDuration(Duration(seconds: st.seconds.round()))}') : null,
            ),
        ],
      ),
    ),
  );

  IconData _icon(int type) => switch (type) {
    1 || 2 || 3 => Icons.trip_origin,
    4 || 5 || 6 => Icons.flag,
    9 || 10 || 11 => Icons.turn_right,
    12 || 13 => Icons.u_turn_left,
    14 || 15 || 16 => Icons.turn_left,
    26 || 27 => Icons.roundabout_right,
    _ => Icons.straight,
  };
}
