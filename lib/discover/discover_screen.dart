import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app/i18n.dart';
import '../app/settings.dart' show glyphsProvider;
import '../app/theme.dart';
import '../app/ui.dart';
import '../gps/location.dart';
import '../pdf/pdf_reader_screen.dart';
import '../map/style_builder.dart' show kLabelFont;
import '../projects/projects_screen.dart' show openPath;
import 'discover.dart';

/// Discover: ready-made A3 maps. Search by name, browse the list (maps for where you stand first) or
/// the map of extents, then add a map to WanoMaps or read it.
class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key, this.query = ''});
  final String query;

  static Future<void> open(BuildContext context, {String query = ''}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DiscoverScreen(query: query)));

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  late final _q = TextEditingController(text: widget.query);
  bool _onMap = false;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(discoverProvider).value ?? const <DiscoverMap>[];
    final pos = ref.watch(locationProvider).position;
    final maps = nearestFirst([for (final m in all) if (m.matches(_q.text)) m], pos?.longitude, pos?.latitude);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Discover maps')),
        actions: [
          IconButton(
            tooltip: _onMap ? tr('List') : tr('Map'),
            icon: Icon(_onMap ? Icons.view_list_outlined : Icons.map_outlined),
            onPressed: () => setState(() => _onMap = !_onMap),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
          child: TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: tr('Search a place or map, e.g. Bontang'),
              suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_q.clear)),
            ),
          ),
        ),
        Expanded(
          child: _onMap
              ? _ExtentMap(maps: maps, onPick: (m) => showDiscoverMap(context, ref, m))
              : maps.isEmpty
                  ? StateMessage(kind: StateKind.empty, title: tr('No map found'), message: tr('Try another place name.'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xl),
                      itemCount: maps.length,
                      separatorBuilder: (_, _) => const SizedBox(height: Space.m),
                      itemBuilder: (_, i) => DiscoverCard(
                        map: maps[i],
                        here: pos != null && maps[i].contains(pos.longitude, pos.latitude),
                        onTap: () => showDiscoverMap(context, ref, maps[i]),
                      ),
                    ),
        ),
      ]),
    );
  }
}

/// A map in the list: preview on the left, title and details on the right.
class DiscoverCard extends StatelessWidget {
  const DiscoverCard({super.key, required this.map, required this.onTap, this.here = false, this.width});
  final DiscoverMap map;
  final VoidCallback onTap;
  final bool here;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: width,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AspectRatio(aspectRatio: 1.414, child: DiscoverThumb(map: map)),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(map.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('${map.kind} · ${map.paper}${here ? ' · ${tr('You are here')}' : ''}',
                    style: t.bodySmall?.copyWith(color: here ? c.accent : c.text2, fontWeight: here ? FontWeight.w600 : null)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class DiscoverThumb extends StatelessWidget {
  const DiscoverThumb({super.key, required this.map});
  final DiscoverMap map;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final fallback = ColoredBox(color: c.bg2, child: Center(child: Icon(Icons.map_outlined, color: c.muted, size: 40)));
    final t = map.thumb;
    return t == null ? fallback : Image.asset(t, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback);
  }
}

/// Details of one map, with "Add to map" (opened like any PDF map) and "Read".
Future<void> showDiscoverMap(BuildContext context, WidgetRef ref, DiscoverMap m) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ClipRRect(borderRadius: BorderRadius.circular(12), child: AspectRatio(aspectRatio: 1.414, child: DiscoverThumb(map: m))),
            const SizedBox(height: Space.m),
            Text(m.title, style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: Space.xs),
            MetaRow(tr('Area'), m.region),
            MetaRow(tr('Type'), '${m.kind} · ${m.paper} · ${tr('georeferenced PDF')}'),
            MetaRow(tr('Source'), m.source),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.chrome_reader_mode_outlined),
                  label: Text(tr('Read')),
                  onPressed: () async {
                    final path = await _copyOut(m);
                    if (c.mounted) await PdfReaderScreen.open(c, path, m.title);
                  },
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: Text(tr('Add to map')),
                  onPressed: () async {
                    final path = await _copyOut(m);
                    if (!c.mounted) return;
                    Navigator.pop(c);
                    if (!context.mounted) return;
                    // import first: openPath needs this screen alive to close its progress dialog
                    await openPath(context, ref, path);
                    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                ),
              ),
            ]),
          ]),
        ),
      ),
    );

/// The PDF out of the app bundle into a file, named after the map (the import uses the file name).
Future<String> _copyOut(DiscoverMap m) async {
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'discover'))..createSync(recursive: true);
  final f = File(p.join(dir.path, '${m.title.replaceAll(RegExp(r'[^\w\- ]+'), '_')}.pdf'));
  if (!f.existsSync()) f.writeAsBytesSync((await rootBundle.load(m.file)).buffer.asUint8List());
  return f.path;
}

/// Where maps exist: each map's extent as a frame with a pin and its name; tap one to open it.
class _ExtentMap extends ConsumerStatefulWidget {
  const _ExtentMap({required this.maps, required this.onPick});
  final List<DiscoverMap> maps;
  final void Function(DiscoverMap) onPick;

  @override
  ConsumerState<_ExtentMap> createState() => _ExtentMapState();
}

class _ExtentMapState extends ConsumerState<_ExtentMap> {
  MapLibreMapController? _c;

  Map<String, Object?> _data() => {
        'type': 'FeatureCollection',
        'features': [
          for (final m in widget.maps) ...[
            {
              'type': 'Feature',
              'properties': {'id': m.id, 'title': m.region.split(',').first},
              'geometry': {'type': 'Point', 'coordinates': m.center},
            },
            {
              'type': 'Feature',
              'properties': {'id': m.id},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [
                  [[m.bbox[0], m.bbox[1]], [m.bbox[2], m.bbox[1]], [m.bbox[2], m.bbox[3]], [m.bbox[0], m.bbox[3]], [m.bbox[0], m.bbox[1]]]
                ],
              },
            },
          ],
        ],
      };

  @override
  void didUpdateWidget(_ExtentMap old) {
    super.didUpdateWidget(old);
    _c?.setGeoJsonSource('dm', _data());
  }

  @override
  Widget build(BuildContext context) {
    final glyphs = ref.watch(glyphsProvider).value;
    if (glyphs == null) return const Center(child: CircularProgressIndicator());
    final accent = WanoColors.of(context).accent;
    final hex = '#${(accent.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final style = {
      'version': 8,
      'glyphs': glyphs,
      'sources': {
        'osm': {'type': 'raster', 'tiles': ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'], 'tileSize': 256, 'attribution': '© OpenStreetMap contributors'},
        'dm': {'type': 'geojson', 'data': {'type': 'FeatureCollection', 'features': []}},
      },
      'layers': [
        {'id': 'osm', 'type': 'raster', 'source': 'osm'},
        {'id': 'dm-frame-fill', 'type': 'fill', 'source': 'dm', 'filter': ['==', ['geometry-type'], 'Polygon'], 'paint': {'fill-color': hex, 'fill-opacity': 0.04}},
        {'id': 'dm-frame', 'type': 'line', 'source': 'dm', 'filter': ['==', ['geometry-type'], 'Polygon'], 'paint': {'line-color': hex, 'line-width': 1, 'line-opacity': 0.5}},
        {'id': 'dm-pin', 'type': 'circle', 'source': 'dm', 'filter': ['==', ['geometry-type'], 'Point'],
          'paint': {'circle-radius': 7, 'circle-color': hex, 'circle-stroke-color': '#FFFFFF', 'circle-stroke-width': 2}},
        {'id': 'dm-label', 'type': 'symbol', 'source': 'dm', 'filter': ['==', ['geometry-type'], 'Point'],
          'layout': {'text-field': ['get', 'title'], 'text-font': kLabelFont, 'text-size': 12, 'text-offset': [0, 1], 'text-anchor': 'top', 'text-max-width': 10},
          'paint': {'text-color': '#17201B', 'text-halo-color': '#FFFFFF', 'text-halo-width': 1.5}},
      ],
    };
    final pos = ref.read(locationProvider).position;
    return MapLibreMap(
      styleString: jsonEncode(style),
      initialCameraPosition: CameraPosition(target: LatLng(pos?.latitude ?? 0.5, pos?.longitude ?? 116.4), zoom: pos == null ? 5.5 : 7),
      onMapCreated: (c) => _c = c,
      // inline GeoJSON in the style string does not render on Android; fill it after load like the main map
      onStyleLoadedCallback: () => _c?.setGeoJsonSource('dm', _data()),
      attributionEnabled: false,
      onMapClick: (pt, _) async {
        final r = Rect.fromCenter(center: Offset(pt.x, pt.y), width: 36, height: 36);
        final hits = await _c?.queryRenderedFeaturesInRect(r, ['dm-pin', 'dm-label', 'dm-frame-fill'], null) ?? const [];
        // smallest map under the finger: a town before its province
        final ids = {for (final h in hits) '${((h as Map)['properties'] as Map?)?['id']}'};
        final picks = widget.maps.where((m) => ids.contains(m.id)).toList()
          ..sort((a, b) => ((a.bbox[2] - a.bbox[0]) * (a.bbox[3] - a.bbox[1])).compareTo((b.bbox[2] - b.bbox[0]) * (b.bbox[3] - b.bbox[1])));
        if (picks.isNotEmpty) widget.onPick(picks.first);
      },
    );
  }
}

