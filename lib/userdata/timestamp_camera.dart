import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/i18n.dart';
import '../gps/location.dart';
import 'annotation.dart';
import 'marker_photos.dart';
import 'providers.dart';

/// Timestamp camera: waits for a GPS fix, takes a photo stamped with date, time, coordinates and the
/// place name (same stamp as marker photos), and keeps it as an observation marker at that spot so the
/// photo shows on the map and goes out with exports. A copy goes to the gallery (setting).
Future<void> openTimestampCamera(BuildContext context, WidgetRef ref) async {
  final gps = ref.read(locationProvider.notifier);
  if (!await gps.start()) {
    if (context.mounted) _snack(context, tr('Turn on location to stamp the photo with its position.'));
    return;
  }
  var pos = ref.read(locationProvider).position;
  if (pos == null && context.mounted) {
    _snack(context, tr('Waiting for GPS…'));
    for (var i = 0; i < 20 && pos == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      pos = ref.read(locationProvider).position;
    }
  }
  if (!context.mounted) return;
  if (pos == null) {
    _snack(context, tr('No GPS position yet. Go outside or wait a moment, then try again.'));
    return;
  }
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final title = 'Photo ${two(now.day)}-${two(now.month)}-${now.year} ${two(now.hour)}:${two(now.minute)}';
  final ll = [pos.longitude, pos.latitude];
  final photo = await captureMarkerPhoto(context, ref, markerLonLat: ll, title: title, gpsFix: (ll, pos.accuracy));
  if (photo == null) return;
  final cat = kMarkerCategories.firstWhere((c) => c.id == 'observation');
  ref.read(annotationsProvider.notifier).upsert(Annotation(
        id: newId(),
        kind: AnnotationKind.marker,
        geometryType: 'Point',
        coordinates: [ll],
        name: title,
        category: cat.id,
        symbol: cat.symbol,
        color: cat.color,
        notes: 'Timestamp camera',
        photos: [photo],
      ));
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 4)));
