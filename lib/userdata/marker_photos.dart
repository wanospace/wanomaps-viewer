/// Camera photos on markers: take, stamp + geotag, keep with the marker, view, share, delete.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../app/i18n.dart';
import '../app/settings.dart';
import '../gps/location.dart';
import '../online/online.dart';
import 'annotation.dart';
import 'geophoto.dart';
import 'providers.dart';

/// Opens the camera and returns the saved photo's file name (in the project's `photos/` folder),
/// or null when cancelled. Position: [gpsFix] (a fix the user just accepted), else the phone's fresh
/// GPS fix, otherwise [markerLonLat].
Future<String?> captureMarkerPhoto(BuildContext context, WidgetRef ref,
    {required List<double> markerLonLat, String title = '', (List<double>, double)? gpsFix}) async {
  final dir = ref.read(annotationsProvider.notifier).photoDir;
  if (dir == null) return null;
  // look the place up while the camera is open (the shot takes longer than the lookup)
  final g0 = ref.read(locationProvider).position;
  final guess = gpsFix?.$1 ?? (g0 != null ? [g0.longitude, g0.latitude] : markerLonLat);
  final placeFuture = ref.read(settingsProvider).photoPlaceName
      ? placeName(guess[0], guess[1], lang: appLanguage)
      : Future<String?>.value();
  final XFile? shot;
  try {
    // 2560 px keeps the stamp sharp while staying light for low-memory phones
    shot = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2560, maxHeight: 2560, imageQuality: 95);
  } on Exception catch (e) {
    if (context.mounted) _snack(context, trf('Camera could not be opened: {e}', {'e': e}));
    return null;
  }
  if (shot == null || !context.mounted) return null;
  final now = DateTime.now();
  final g = ref.read(locationProvider);
  final fix = g.position;
  final showAlt = ref.read(settingsProvider).photoAltitude;
  final fresh = fix != null && g.status == GpsStatus.active && now.difference(fix.timestamp).inSeconds.abs() < 30;
  final stamp = gpsFix != null
      ? GeoStamp(lon: gpsFix.$1[0], lat: gpsFix.$1[1], time: now, fromGps: true, accuracy: gpsFix.$2, title: title,
          altitude: fresh && fix.altitude != 0 ? fix.altitude : null, showAltitude: showAlt)
      : GeoStamp(
          lon: fresh ? fix.longitude : markerLonLat[0],
          lat: fresh ? fix.latitude : markerLonLat[1],
          time: now,
          fromGps: fresh,
          accuracy: fresh ? fix.accuracy : null,
          altitude: fresh && fix.altitude != 0 ? fix.altitude : null,
          title: title,
          showAltitude: showAlt,
        );
  // the name is used only when the stamp position is the one that was looked up (within ~300 m)
  String? place;
  if ((stamp.lon - guess[0]).abs() < 0.003 && (stamp.lat - guess[1]).abs() < 0.003) {
    place = await placeFuture.timeout(const Duration(seconds: 6), onTimeout: () => null);
  }
  if (!context.mounted) return null;
  final stamped = place == null
      ? stamp
      : GeoStamp(lon: stamp.lon, lat: stamp.lat, time: stamp.time, fromGps: stamp.fromGps,
          accuracy: stamp.accuracy, altitude: stamp.altitude, title: stamp.title, place: place, showAltitude: stamp.showAltitude);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 20),
        Expanded(child: Text(tr('Adding coordinates to the photo…'))),
      ])),
    ),
  );
  try {
    final jpeg = await stampPhoto(await shot.readAsBytes(), stamped, stamped.lines(tr: tr));
    final t = now;
    String two(int v) => v.toString().padLeft(2, '0');
    final name = 'WanoMaps_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
    final path = await savePhoto(dir, name, jpeg);
    var gallery = '';
    if (ref.read(settingsProvider).photoToGallery) {
      try {
        if (await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true)) {
          await Gal.putImage(path, album: 'WanoMaps');
          gallery = tr(' · copy in the gallery (album WanoMaps)');
        }
      } on GalException catch (e) {
        gallery = trf(' · not saved to the gallery: {e}', {'e': e.type.message});
      }
    }
    try {
      File(shot.path).deleteSync(); // the unstamped camera file in the app cache
    } on FileSystemException {
      // cache is cleared by the system anyway
    }
    if (context.mounted) {
      Navigator.pop(context);
      _snack(context, '${tr(stamp.fromGps ? 'Photo saved with GPS position' : 'Photo saved with the marker position (no GPS fix)')}$gallery');
    }
    return p.basename(path);
  } on Object catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      _snack(context, trf('Photo could not be saved: {e}', {'e': e}));
    }
    return null;
  }
}

/// Copies a photo from the gallery into the project's `photos/` folder, unchanged (no stamp: it was not
/// taken here and now). Returns its file name, or null when cancelled.
Future<String?> pickMarkerPhoto(BuildContext context, WidgetRef ref) async {
  final dir = ref.read(annotationsProvider.notifier).photoDir;
  if (dir == null) return null;
  final XFile? pick;
  try {
    pick = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2560, maxHeight: 2560, imageQuality: 92);
  } on Exception catch (e) {
    if (context.mounted) _snack(context, trf('Gallery could not be opened: {e}', {'e': e}));
    return null;
  }
  if (pick == null) return null;
  try {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final path = await savePhoto(dir, 'Gallery_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}', await pick.readAsBytes());
    return p.basename(path);
  } on Object catch (e) {
    if (context.mounted) _snack(context, trf('Photo could not be saved: {e}', {'e': e}));
    return null;
  }
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));

/// Thumbnails of a marker's photos with a button to take another.
class MarkerPhotoStrip extends ConsumerWidget {
  const MarkerPhotoStrip({super.key, required this.annotation, this.onChanged});
  final Annotation annotation;
  final VoidCallback? onChanged; // set by the edit form: redraw, don't save yet

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dir = ref.read(annotationsProvider.notifier).photoDir;
    final a = annotation;
    return SizedBox(
      height: 92,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final (i, f) in a.photos.indexed)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _PhotoViewer(id: a.id, index: i, draft: onChanged == null ? null : a, onChanged: onChanged))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: dir == null
                    ? const SizedBox(width: 92)
                    : Image.file(File(p.join(dir, f)), width: 92, height: 92, fit: BoxFit.cover, cacheWidth: 276,
                        errorBuilder: (_, _, _) => const SizedBox(width: 92, child: Icon(Icons.broken_image_outlined))),
              ),
            ),
          ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(fixedSize: const Size(92, 92), padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
          onPressed: () async {
            final from = await showModalBottomSheet<String>(
              context: context,
              showDragHandle: true,
              builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: Text(tr('Take a photo with the WanoMaps stamp')),
                    subtitle: Text(tr('Date, time, coordinates and place on the picture')),
                    onTap: () => Navigator.pop(c, 'camera'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.photo_library_outlined),
                    title: Text(tr('Choose from the gallery')),
                    subtitle: Text(tr('A photo already on the phone, kept as it is')),
                    onTap: () => Navigator.pop(c, 'gallery'),
                  ),
                ]),
              ),
            );
            if (from == null || !context.mounted) return;
            final name = from == 'camera'
                ? await captureMarkerPhoto(context, ref, markerLonLat: a.point, title: a.displayName)
                : await pickMarkerPhoto(context, ref);
            if (name == null) return;
            a.photos = [...a.photos, name];
            // in the edit form the marker is saved with Save (a new one must not appear if cancelled)
            onChanged == null ? ref.read(annotationsProvider.notifier).upsert(a) : onChanged!();
          },
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.add_a_photo_outlined),
            const SizedBox(height: 4),
            Text(tr('Photo'), style: const TextStyle(fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

class _PhotoViewer extends ConsumerStatefulWidget {
  const _PhotoViewer({required this.id, required this.index, this.draft, this.onChanged});
  final String id;
  final int index;
  // opened from the edit form: show and change the form's copy (also a new, unsaved marker);
  // files are deleted by the form on Save, so Cancel keeps them
  final Annotation? draft;
  final VoidCallback? onChanged;

  @override
  ConsumerState<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends ConsumerState<_PhotoViewer> {
  late final PageController pages = PageController(initialPage: widget.index);
  late int index = widget.index;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.draft ?? ref.watch(annotationsProvider).where((x) => x.id == widget.id).firstOrNull;
    final dir = ref.read(annotationsProvider.notifier).photoDir;
    if (a == null || a.photos.isEmpty || dir == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(tr('No photo'))));
    }
    index = index.clamp(0, a.photos.length - 1);
    final path = p.join(dir, a.photos[index]);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${a.displayName} · ${index + 1}/${a.photos.length}'),
        actions: [
          IconButton(
            tooltip: tr('Share'),
            icon: const Icon(Icons.share_outlined),
            onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'image/jpeg')])),
          ),
          IconButton(
            tooltip: tr('Delete'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  title: Text(tr('Delete this photo?')),
                  content: Text(tr('It is removed from this marker. A copy in the phone gallery is not touched.')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Delete'))),
                  ],
                ),
              );
              if (ok != true) return;
              final name = a.photos[index];
              final ctl = ref.read(annotationsProvider.notifier);
              final rest = [...a.photos]..removeAt(index);
              if (widget.draft != null) {
                setState(() => a.photos = rest);
                widget.onChanged?.call();
              } else {
                ctl.upsert(a..photos = rest);
                ctl.deletePhotoFile(name);
              }
              if (a.photos.isEmpty && context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: PageView(
        controller: pages,
        onPageChanged: (i) => setState(() => index = i),
        children: [
          for (final f in a.photos)
            InteractiveViewer(maxScale: 6, child: Center(child: Image.file(File(p.join(dir, f))))),
        ],
      ),
    );
  }
}
