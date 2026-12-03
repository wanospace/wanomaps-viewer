import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../app/settings.dart';
import '../geo/geodesy.dart';
import '../online/online.dart';
import '../projects/project_library.dart';
import '../userdata/annotation.dart';
import '../userdata/providers.dart';
import '../wmp/gpkg_reader.dart';
import '../wmp/wmp_manifest.dart';
import 'map_target.dart';
import '../app/i18n.dart';

class _Hit {
  const _Hit(this.icon, this.title, this.subtitle, this.resolve);
  final IconData icon;
  final String title, subtitle;
  final MapTarget? Function() resolve; // lazily (feature geometry is read only when chosen)
}

/// One search box for coordinates, the user's markers/drawings, project layers and features
/// (offline), plus online place search on request.
Future<MapTarget?> showSearchSheet(BuildContext context, {required WmpManifest? manifest, required List<double> center}) {
  return showModalBottomSheet<MapTarget>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _SearchSheet(manifest: manifest, center: center),
  );
}

class _SearchSheet extends ConsumerStatefulWidget {
  const _SearchSheet({required this.manifest, required this.center});
  final WmpManifest? manifest;
  final List<double> center;

  @override
  ConsumerState<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends ConsumerState<_SearchSheet> {
  final _q = TextEditingController();
  List<_Hit> _local = const [];
  List<Place>? _places;
  String? _onlineError;
  bool _busy = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _update(String text) {
    setState(() {
      _local = _searchLocal(text.trim());
      _places = null;
      _onlineError = null;
    });
  }

  List<_Hit> _searchLocal(String q) {
    if (q.isEmpty) return const [];
    final hits = <_Hit>[];
    final dms = ref.read(settingsProvider).coordFormat == 'dms';
    final c = parseCoordinate(q);
    if (c != null) {
      hits.add(_Hit(Icons.my_location, '${formatCoord(c[1], true, dms)}, ${formatCoord(c[0], false, dms)}', 'Coordinate (WGS84)',
          () => MapTarget.point(c[0], c[1])));
    }
    final lq = q.toLowerCase();
    for (final a in ref.read(annotationsProvider)) {
      if ('${a.displayName} ${a.description} ${a.notes}'.toLowerCase().contains(lq)) {
        hits.add(_Hit(
          a.kind == AnnotationKind.marker ? Icons.place : Icons.draw_outlined,
          a.displayName,
          a.kind == AnnotationKind.marker ? 'My marker · ${categoryOf(a.category).label}' : 'My ${a.kind.name}',
          () => MapTarget.geometry(a.geometry),
        ));
      }
    }
    final m = widget.manifest;
    final project = ref.read(openProjectProvider);
    if (m != null && project != null) {
      for (final l in m.layers) {
        if (l.name.toLowerCase().contains(lq) && l.extent != null) {
          final e = l.extent!;
          hits.add(_Hit(Icons.layers_outlined, l.name, 'Layer', () => MapTarget(bounds: [e.west, e.south, e.east, e.north])));
        }
      }
      final gpkgPath = p.join(project.dir, 'data', 'vectors.gpkg');
      if (q.length >= 2 && File(gpkgPath).existsSync()) {
        final r = GpkgReader(gpkgPath);
        try {
          for (final l in m.layers.where((l) => l.isVector && l.table != null)) {
            for (final rec in r.search(l, q, limit: 20)) {
              final label = l.fields
                  .where((f) => f.type == 'string')
                  .map((f) => rec.attributes[f.name])
                  .firstWhere((v) => v != null && '$v'.toLowerCase().contains(lq), orElse: () => null);
              final fid = rec.wmpFid;
              hits.add(_Hit(Icons.travel_explore, '${label ?? 'Feature $fid'}', 'Feature · ${l.name}', () {
                final g = GpkgReader(gpkgPath);
                try {
                  final full = g.byWmpFid(l, fid)?.geometry.toGeoJson();
                  return full == null ? null : MapTarget.geometry(full);
                } finally {
                  g.close();
                }
              }));
            }
          }
        } catch (_) {
          // a damaged table must not break the search box
        } finally {
          r.close();
        }
      }
    }
    return hits;
  }

  bool get _onlineOn => ref.read(settingsProvider).onlineServices;

  Future<void> _online() async {
    if (!_onlineOn) return;
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _onlineError = null;
    });
    try {
      final r = await searchPlaces(q, near: widget.center);
      if (mounted) setState(() => _places = r);
    } on OnlineException catch (e) {
      if (mounted) setState(() => _onlineError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _update,
              onSubmitted: (_) => _online(),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: tr('Place, address, coordinate, marker, feature…'),
                border: const OutlineInputBorder(),
                suffixIcon: _q.text.isEmpty
                    ? null
                    : IconButton(icon: const Icon(Icons.clear), onPressed: () {
                        _q.clear();
                        _update('');
                      }),
              ),
            ),
          ),
          Expanded(
            child: ListView(children: [
              if (_q.text.trim().isEmpty)
                ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text(tr('Search tips')),
                  subtitle: Text('Coordinates: -6.2088, 106.8456 or 6°12\'31"S 106°50\'44"E\n'
                      'Your markers, project layers and feature attributes are searched on the phone.\n'
                      'Places and addresses are searched online (OpenStreetMap Nominatim) when you press Search '
                      '— if Online services are on in Settings.'),
                ),
              for (final h in _local)
                ListTile(
                  leading: Icon(h.icon),
                  title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(h.subtitle),
                  onTap: () {
                    final target = h.resolve();
                    if (target != null) Navigator.pop(context, target);
                  },
                ),
              if (_q.text.trim().isNotEmpty && ref.watch(settingsProvider).onlineServices) ...[
                const Divider(),
                ListTile(
                  leading: _busy ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.public),
                  title: Text('Search places online for "${_q.text.trim()}"'),
                  subtitle: Text(tr('Needs internet · OpenStreetMap Nominatim')),
                  onTap: _busy ? null : _online,
                ),
                if (_onlineError != null)
                  ListTile(leading: Icon(Icons.cloud_off, color: Theme.of(context).colorScheme.error), title: Text(_onlineError!)),
                if (_places != null && _places!.isEmpty) ListTile(title: Text(tr('No places found'))),
                for (final pl in _places ?? const <Place>[])
                  ListTile(
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(pl.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(pl.detail, maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.pop(
                        context,
                        MapTarget(
                          bounds: pl.bounds ?? [pl.lon, pl.lat, pl.lon, pl.lat],
                          zoom: 16,
                          highlight: {'type': 'Point', 'coordinates': [pl.lon, pl.lat]},
                        )),
                  ),
                if (_places != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(tr('Search results © OpenStreetMap contributors, ODbL'), style: t.bodySmall),
                  ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
