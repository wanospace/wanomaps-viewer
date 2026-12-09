import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../geo/elevation.dart';
import '../geo/geodesy.dart';
import '../map/map_target.dart';
import '../userdata/export_ui.dart';
import '../userdata/providers.dart';
import '../userdata/track.dart';
import 'elevation_sheet.dart';
import 'battery.dart';
import 'location.dart';
import 'recorder.dart';
import '../app/i18n.dart';

String _date(DateTime? t) {
  if (t == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// Opens tracking as a sheet over the map (no separate tab): GPS status, recording, saved tracks.
Future<void> showTrackingSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.3,
        maxChildSize: 0.95,
        builder: (_, sc) => TrackingPanel(scroll: sc),
      ),
    );

/// GPS status, track recording (real fixes only) and the saved-track history.
class TrackingPanel extends ConsumerStatefulWidget {
  const TrackingPanel({super.key, this.scroll});
  final ScrollController? scroll;

  @override
  ConsumerState<TrackingPanel> createState() => _TrackingPanelState();
}

class _TrackingPanelState extends ConsumerState<TrackingPanel> {
  Timer? _tick; // refreshes the elapsed time while recording

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final now = DateTime.now();
    final name = 'Track ${_date(now)}';
    final err = await ref.read(recorderProvider.notifier).start(name);
    if (!mounted) return;
    if (err != null) {
      final g = ref.read(locationProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
        persist: false,
        content: Text(err),
        action: g.status == GpsStatus.deniedForever || g.status == GpsStatus.serviceDisabled
            ? SnackBarAction(label: tr('Settings'), onPressed: ref.read(locationProvider.notifier).openSettings)
            : null,
        ),
      );
    }
  }

  Future<void> _stop() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Stop and save the track?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Keep recording'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Stop & save'))),
        ],
      ),
    );
    if (ok != true) return;
    final t = await ref.read(recorderProvider.notifier).stop();
    if (!mounted) return;
    if (t == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Track discarded: fewer than 2 GPS points were recorded.'))));
    } else {
      ref.read(visibleTracksProvider.notifier).set(t.id, true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "${t.name}"')));
    }
  }

  void _showOnMap(Track t) {
    final f = t.toFeature();
    if (f == null) return;
    ref.read(visibleTracksProvider.notifier).set(t.id, true);
    ref.read(mapTargetProvider.notifier).state = MapTarget(bounds: geometryBounds(f['geometry'] as Map<String, Object?>)!);
    Navigator.maybePop(context);
  }

  Future<void> _rename(Track t) async {
    final c = TextEditingController(text: t.name);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Rename track')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text(tr('Save'))),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    (await ref.read(trackStoreProvider.future)).rename(t, name);
    ref.read(tracksVersionProvider.notifier).bump();
  }

  Future<void> _delete(Track t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Delete "${t.name}"?'),
        content: Text(tr('The track and its GPS points are removed from this phone. This cannot be undone.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    ref.read(visibleTracksProvider.notifier).set(t.id, false);
    (await ref.read(trackStoreProvider.future)).delete(t);
    ref.read(tracksVersionProvider.notifier).bump();
  }

  @override
  Widget build(BuildContext context) {
    final gps = ref.watch(locationProvider);
    final rec = ref.watch(recorderProvider);
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final visible = ref.watch(visibleTracksProvider);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    if (rec.status != RecStatus.idle && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
    } else if (rec.status == RecStatus.idle && _tick != null) {
      _tick!.cancel();
      _tick = null;
    }
    final stats = rec.stats;
    final elapsed = rec.track?.start == null ? Duration.zero : DateTime.now().difference(rec.track!.start!);
    Widget stat(String k, String v) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            Text(v, style: t.titleMedium),
            Text(k, style: t.bodySmall),
        ],
      ),
        );
    return Material(
      color: Colors.transparent,
      child: ListView(
        controller: widget.scroll,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          Row(
            children: [
          Expanded(child: Text(tr('Tracking'), style: t.titleLarge)),
          if (tracks.isNotEmpty)
            IconButton(
              tooltip: tr('Export all tracks'),
              icon: const Icon(Icons.ios_share),
              onPressed: () => exportUserData(context, tracks: tracks, baseName: 'WanoMaps tracks'),
            ),
            ],
          ),
        Card(
          child: ListTile(
            leading: Icon(
              gps.hasFix ? Icons.gps_fixed : (gps.status == GpsStatus.off ? Icons.gps_not_fixed : Icons.gps_off),
              color: gps.hasFix ? Colors.green.shade700 : (gps.status == GpsStatus.off ? null : scheme.error),
            ),
            title: Text(gps.hasFix ? 'GPS active · accuracy ±${gps.position!.accuracy.round()} m' : gps.statusText),
              subtitle: Text(
                gps.position == null
                ? 'Uses the phone\'s GPS (no simulated positions).'
                : '${formatCoord(gps.position!.latitude, true, false)}, ${formatCoord(gps.position!.longitude, false, false)}'
                    '${gps.position!.altitude != 0 ? ' · alt ${gps.position!.altitude.round()} m' : ''}'
                          '${gps.heading != null ? ' · heading ${gps.heading!.round()}°' : ''}',
              ),
            trailing: gps.status == GpsStatus.off
                ? TextButton(onPressed: () => ref.read(locationProvider.notifier).start(), child: Text(tr('Turn on')))
                : (gps.status == GpsStatus.denied || gps.status == GpsStatus.deniedForever || gps.status == GpsStatus.serviceDisabled)
                    ? TextButton(onPressed: ref.read(locationProvider.notifier).openSettings, child: Text(tr('Settings')))
                    : null,
          ),
        ),
          const BatteryHint(),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                if (rec.status == RecStatus.recording) const Icon(Icons.fiber_manual_record, color: Color(0xFFD81B60), size: 16),
                if (rec.status == RecStatus.paused) const Icon(Icons.pause, size: 16),
                if (rec.status != RecStatus.idle) const SizedBox(width: 6),
                Expanded(
                        child: Text(switch (rec.status) {
                          RecStatus.idle => 'Record a track',
                          RecStatus.recording => 'Recording · ${rec.track?.name ?? ''}',
                          RecStatus.paused => 'Paused · ${rec.track?.name ?? ''}',
                        }, style: t.titleMedium),
                      ),
                    ],
                  ),
              if (rec.status == RecStatus.idle)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      'Keeps recording with the screen locked (a notification shows while recording). '
                      'Fixes worse than ±${TrackRecorder.maxAccuracy.round()} m are skipped. '
                      'Battery: GPS uses noticeably more power — stop the track when done.',
                        style: t.bodySmall,
                      ),
                ),
              if (rec.status != RecStatus.idle) ...[
                const SizedBox(height: 12),
                    Row(
                      children: [
                  stat('Distance', formatDistance(stats.meters)),
                  stat('Elapsed', formatDuration(elapsed)),
                  stat('Moving', formatDuration(stats.moving)),
                      ],
                    ),
                const SizedBox(height: 10),
                    Row(
                      children: [
                  stat('Avg speed', formatSpeed(stats.avgSpeed)),
                  stat('Max speed', formatSpeed(stats.maxSpeed)),
                  stat('Points', '${rec.points.length}${rec.rejected > 0 ? ' (+${rec.rejected} skipped)' : ''}'),
                      ],
                    ),
                if (Climb(rec.points.map((p) => p.alt), threshold: 5) case final c when c.hasData) ...[
                  const SizedBox(height: 10),
                      Row(
                        children: [
                    stat(tr('Elevation (GPS)'), rec.points.last.alt == null ? '—' : '${rec.points.last.alt!.round()} m'),
                    stat(tr('Climb (GPS)'), '↑ ${c.ascent.round()} m'),
                    stat(tr('Descent (GPS)'), '↓ ${c.descent.round()} m'),
                        ],
                      ),
                ],
              ],
              const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                if (rec.status == RecStatus.idle)
                  FilledButton.icon(onPressed: _start, icon: const Icon(Icons.fiber_manual_record), label: Text(tr('Start recording'))),
                if (rec.status == RecStatus.recording)
                        FilledButton.tonalIcon(
                          onPressed: ref.read(recorderProvider.notifier).pause,
                          icon: const Icon(Icons.pause),
                          label: Text(tr('Pause')),
                        ),
                if (rec.status == RecStatus.paused)
                        FilledButton.tonalIcon(
                          onPressed: ref.read(recorderProvider.notifier).resume,
                          icon: const Icon(Icons.play_arrow),
                          label: Text(tr('Resume')),
                        ),
                if (rec.status != RecStatus.idle) ...[
                  FilledButton.icon(onPressed: _stop, icon: const Icon(Icons.stop), label: Text(tr('Stop & save'))),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.map_outlined),
                    label: Text(tr('Back to map')),
                  ),
                ],
                    ],
                  ),
                ],
              ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          child: Text(tr('Saved tracks'), style: t.titleSmall?.copyWith(color: scheme.primary)),
        ),
        if (tracks.isEmpty)
            ListTile(
              leading: Icon(Icons.route_outlined),
              title: Text(tr('No tracks yet')),
              subtitle: Text(tr('Recorded tracks are stored on this phone.')),
            ),
        for (final trk in tracks)
          Card(
            child: ListTile(
              leading: Checkbox(
                value: visible.contains(trk.id),
                onChanged: (v) => ref.read(visibleTracksProvider.notifier).set(trk.id, v ?? false),
              ),
              title: Text(trk.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${formatDistance(trk.meters)} · ${formatDuration(trk.moving)} moving · '
                  'avg ${formatSpeed(trk.avgSpeed)} · ${trk.pointCount} pts\n${_date(trk.start)}',
                ),
              isThreeLine: true,
              onTap: () => _showOnMap(trk),
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'map':
                      _showOnMap(trk);
                    case 'elevation':
                      showElevationSheet(context, trk);
                    case 'rename':
                      _rename(trk);
                    case 'export':
                      exportUserData(context, tracks: [trk], baseName: trk.name);
                    case 'delete':
                      _delete(trk);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'map', child: Text(tr('Show on map'))),
                  PopupMenuItem(value: 'elevation', child: Text(tr('Elevation profile'))),
                  PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                  PopupMenuItem(value: 'export', child: Text(tr('Export (GPX, KML, KMZ, GeoJSON)'))),
                  PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
          Consumer(
            builder: (context, ref, _) {
          final anns = ref.watch(annotationsProvider);
          final all = ref.watch(tracksProvider).value ?? const <Track>[];
          return ListTile(
            leading: const Icon(Icons.ios_share),
            title: Text(tr('Export my data')),
            subtitle: Text(tr('Markers, drawings and tracks · pick by type, date or item')),
            onTap: () => exportUserData(context, annotations: anns, tracks: all, baseName: 'WanoMaps data'),
          );
            },
          ),
        ],
      ),
    );
  }
}
