/// Where a new marker goes: the crosshair, the GPS position, or a coordinate the user types.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/settings.dart';
import '../geo/geodesy.dart';
import '../geo/utm.dart';
import '../gps/location.dart';
import '../app/i18n.dart';

enum MarkSource { crosshair, gps, photo, coordinates }

Future<MarkSource?> showMarkSourceSheet(BuildContext context) => showModalBottomSheet<MarkSource>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(tr('Add a marker'), style: Theme.of(c).textTheme.titleLarge),
          ),
          ListTile(
            leading: const Icon(Icons.center_focus_strong_outlined),
            title: Text(tr('At the crosshair')),
            subtitle: Text(tr('The point you aim at in the middle of the map')),
            onTap: () => Navigator.pop(c, MarkSource.crosshair),
          ),
          ListTile(
            leading: const Icon(Icons.my_location),
            title: Text(tr('At my GPS position')),
            subtitle: Text(tr('Where you are standing now')),
            onTap: () => Navigator.pop(c, MarkSource.gps),
          ),
          ListTile(
            leading: const Icon(Icons.add_a_photo_outlined),
            title: Text(tr('Photo at my position')),
            subtitle: Text(tr('Take a photo stamped and geotagged with your GPS coordinates')),
            onTap: () => Navigator.pop(c, MarkSource.photo),
          ),
          ListTile(
            leading: const Icon(Icons.keyboard_outlined),
            title: Text(tr('Enter coordinates')),
            subtitle: Text(tr('Lat/long (decimal or DMS) or UTM — find where a coordinate is')),
            onTap: () => Navigator.pop(c, MarkSource.coordinates),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );

/// Waits for a real GPS fix and lets the user accept it once the accuracy is shown.
/// Returns `(lonLat, accuracy m)` or null.
Future<(List<double>, double)?> pickGpsPosition(BuildContext context, WidgetRef ref) async {
  final gps = ref.read(locationProvider.notifier);
  if (ref.read(locationProvider).status != GpsStatus.active) await gps.start();
  if (!context.mounted) return null;
  return showDialog<(List<double>, double)>(
    context: context,
    builder: (c) => Consumer(builder: (c, ref, _) {
      final g = ref.watch(locationProvider);
      final p = g.position;
      final fresh = p != null && g.status == GpsStatus.active && DateTime.now().difference(p.timestamp).inSeconds < 30;
      final format = ref.watch(settingsProvider).coordFormat;
      final problem = switch (g.status) {
        GpsStatus.serviceDisabled || GpsStatus.denied || GpsStatus.deniedForever || GpsStatus.error => true,
        _ => false,
      };
      return AlertDialog(
        icon: Icon(fresh ? Icons.gps_fixed : Icons.gps_not_fixed),
        title: Text(tr('My GPS position')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (fresh) ...[
            Text(formatPosition(p.longitude, p.latitude, format), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(trf(p.accuracy > 20 ? 'Accuracy ±{m} m — wait a moment for a better fix' : 'Accuracy ±{m} m', {'m': p.accuracy.round()}),
                style: TextStyle(color: p.accuracy > 20 ? Theme.of(c).colorScheme.error : null)),
          ] else if (problem)
            Text(g.statusText)
          else ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Text(tr('Waiting for a GPS fix… Under open sky this usually takes a few seconds.')),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
          if (problem && g.status != GpsStatus.error)
            TextButton(onPressed: gps.openSettings, child: Text(tr('Open settings')))
          else
            FilledButton(
              onPressed: fresh ? () => Navigator.pop(c, ([p.longitude, p.latitude], p.accuracy)) : null,
              child: Text(tr('Use this position')),
            ),
        ],
      );
    }),
  );
}

enum CoordinateAction { show, mark }

/// Type a coordinate in any supported format; the parsed position is shown live (in every format)
/// before it is used. Returns `(lonLat, typed text, action)`.
Future<(List<double>, String, CoordinateAction)?> showCoordinateInput(BuildContext context) =>
    showDialog<(List<double>, String, CoordinateAction)>(context: context, builder: (_) => const _CoordinateDialog());

class _CoordinateDialog extends StatefulWidget {
  const _CoordinateDialog();

  @override
  State<_CoordinateDialog> createState() => _CoordinateDialogState();
}

class _CoordinateDialogState extends State<_CoordinateDialog> {
  final c = TextEditingController();
  List<double>? ll;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final p = ll;
    return AlertDialog(
      title: Text(tr('Enter coordinates')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: c,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: '-0.5123, 117.1456'),
            onChanged: (v) => setState(() => ll = parseCoordinate(v)),
          ),
          const SizedBox(height: 8),
          if (p != null) ...[
            Text(tr('Found'), style: t.labelMedium?.copyWith(color: scheme.primary)),
            Text(formatPosition(p[0], p[1], 'dd')),
            Text(formatPosition(p[0], p[1], 'dms')),
            Text('UTM ${lonLatToUtm(p[0], p[1]).format()}'),
          ] else
            Text(
              c.text.trim().isEmpty
                  ? 'Examples:\n-0.5123, 117.1456\n0°30′44″S 117°08′44″E\n50M 515000 9943000 (UTM zone, easting, northing)'
                  : 'Not a coordinate yet. Latitude comes first: -0.5123, 117.1456. UTM needs zone + letter: 50N 542624 82178.',
              style: t.bodySmall,
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        TextButton(
          onPressed: p == null ? null : () => Navigator.pop(context, (p, c.text.trim(), CoordinateAction.show)),
          child: Text(tr('Show')),
        ),
        FilledButton(
          onPressed: p == null ? null : () => Navigator.pop(context, (p, c.text.trim(), CoordinateAction.mark)),
          child: Text(tr('Add marker')),
        ),
      ],
      actionsOverflowButtonSpacing: 4,
    );
  }
}
