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

  void setMode(TravelMode m) {
    mode = m;
    notifyListeners();
  }

  void setStart(List<double>? p) {
    start = p;
    notifyListeners();
  }

  void clear() {
    start = null;
    destination = null;
    result = null;
    error = null;
    busy = false;
    notifyListeners();
  }

  Future<void> compute(List<double> from, List<double> to) async {
    destination = to;
    busy = true;
    error = null;
    notifyListeners();
    try {
      result = await fetchRoute(from, to, mode);
    } on OnlineException catch (e) {
      result = null;
      error = e.message;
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('No GPS fix yet. Move the crosshair to your start and press "Start here", or wait for GPS.'))));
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

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final r = route.result;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      child: Material(
        elevation: 1,
        color: s.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: s.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text(tr('Route'), style: t.titleSmall)),
              Icon(Icons.public, size: 14, color: s.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(tr('Online only'), style: t.labelSmall),
              IconButton(tooltip: tr('Close'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: onClose),
            ]),
            if (r != null)
              Text('${formatDistance(r.meters)} · ${formatDuration(Duration(seconds: r.seconds.round()))} '
                  '${r.mode == TravelMode.walking ? 'walking' : 'driving'}', style: t.titleMedium)
            else if (route.error != null)
              Text(route.error!, style: t.bodyMedium?.copyWith(color: s.error))
            else
              Text(
                  'Start: ${route.start == null ? 'my location (GPS)' : 'set point'}. '
                  'Put the crosshair on the destination, then press Go.',
                  style: t.bodyMedium),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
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
                  OutlinedButton.icon(onPressed: () => _steps(context, r), icon: const Icon(Icons.list, size: 18), label: Text('${r.steps.length} steps')),
                  IconButton(tooltip: tr('Clear route'), onPressed: route.clear, icon: const Icon(Icons.delete_sweep_outlined)),
                ],
              ]),
            ),
          ]),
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
          builder: (_, sc) => ListView(controller: sc, children: [
            ListTile(
              title: Text('${formatDistance(r.meters)} · ${formatDuration(Duration(seconds: r.seconds.round()))}', style: Theme.of(c).textTheme.titleLarge),
              subtitle: Text(tr('Valhalla (FOSSGIS) · © OpenStreetMap contributors. Check the route on site — data can be incomplete.')),
            ),
            for (final st in r.steps)
              ListTile(
                dense: true,
                leading: Icon(_icon(st.type)),
                title: Text(st.instruction),
                subtitle: st.meters > 0 ? Text('${formatDistance(st.meters)} · ${formatDuration(Duration(seconds: st.seconds.round()))}') : null,
              ),
          ]),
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
