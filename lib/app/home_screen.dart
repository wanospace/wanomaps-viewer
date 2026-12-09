import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../account/account.dart' show kMemberBasemaps;
import '../account/account_screen.dart' show requireMember;
import '../discover/discover.dart';
import '../discover/discover_screen.dart';
import '../gps/location.dart';
import '../map/basemaps.dart';
import '../map/hillshade_preview.dart';
import '../userdata/timestamp_camera.dart';
import 'brand.dart';
import 'i18n.dart';
import 'settings.dart';
import 'theme.dart';

/// Tabs of the app shell, in navigation-bar order.
const kTabHome = 0, kTabMap = 1, kTabWorkspace = 2, kTabSettings = 3;

final currentTabProvider = StateProvider<int>((ref) => kTabHome); // the app opens on the start screen

/// Bumped to ask the map to open Map intelligence (from the Workspace shortcut).
final intelRequestProvider = StateProvider<int>((ref) => 0);

/// The Basemap row, so its card can scroll to it.
final _basemapKey = GlobalKey();

/// Where Discover suggestions are centred when there is no GPS fix yet (Bontang).
const _fallback = (lon: 117.47, lat: 0.13);

/// Start screen: three ways in. A basemap to go straight to the map in that mode, Discover for
/// ready-made A3 maps (nearest first), and the timestamp camera. Everything else lives in Maps.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    final pos = ref.watch(locationProvider).position;
    final maps = nearestFirst(ref.watch(discoverProvider).value ?? const <DiscoverMap>[], pos?.longitude, pos?.latitude);
    final lon = pos?.longitude ?? _fallback.lon, lat = pos?.latitude ?? _fallback.lat;
    // the regency/city map for here (village maps share its area, so they are not suggested twice)
    final near = maps.where((m) => m.kind != 'Batas desa').firstOrNull;

    Future<void> useBasemap(String id) async {
      if (kMemberBasemaps.contains(id) && !await requireMember(context, ref, 'The topographic map is for members.')) return;
      ref.read(settingsProvider.notifier).update((s) => s.copyWith(basemap: id));
      ref.read(currentTabProvider.notifier).state = kTabMap;
    }

    final slides = [
      _Slide(
        art: _DiscoverArt([for (final m in maps.where((m) => m.kind != 'Batas desa').take(3)) if (m.thumb != null) m.thumb!]),
        kicker: tr('Discover'),
        title: tr('Ready-made maps of East Kalimantan'),
        action: tr('Browse maps'),
        onTap: () => DiscoverScreen.open(context),
      ),
      if (near != null)
        _Slide(
          image: near.thumb, // the map itself
          kicker: pos != null && near.contains(lon, lat) ? tr('Where you are') : tr('Near you'),
          title: near.title,
          action: tr('Open'),
          onTap: () => showDiscoverMap(context, ref, near),
        ),
      _Slide(
        icon: Icons.photo_camera_outlined,
        art: _CameraArt(lon: pos?.longitude, lat: pos?.latitude),
        kicker: tr('Camera'),
        title: tr('Photos stamped with time, coordinates and place'),
        action: tr('Take a photo'),
        onTap: () => openTimestampCamera(context, ref),
      ),
      _Slide(
        art: _BasemapArt(lon: lon, lat: lat),
        kicker: tr('Basemap'),
        title: tr('Street, satellite, terrain or topographic map'),
        action: tr('Choose'),
        onTap: () => Scrollable.ensureVisible(_basemapKey.currentContext!, duration: const Duration(milliseconds: 400), alignment: 0.1),
      ),
    ];

    final basemaps = [
      for (final b in basemapCatalogue(const BasemapSettings()))
        if (b.online && b.hasSource) b,
    ];

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.only(bottom: Space.xxl), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.m),
            child: Row(children: [
              WanoMark(size: 30, color: c.accent),
              const SizedBox(width: Space.s),
              WanoWordmark(size: 22, color: c.text),
              const Spacer(),
              _LocationChip(pos != null),
            ]),
          ),
          _HeroCarousel(slides: slides),
          KeyedSubtree(key: _basemapKey, child: _Section(title: tr('Basemap'), subtitle: tr('Tap one to open the map in that mode'))),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              itemCount: basemaps.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.m),
              itemBuilder: (_, i) => _BasemapTile(def: basemaps[i], lon: lon, lat: lat, onTap: () => useBasemap(basemaps[i].id)),
            ),
          ),
          _Section(
            title: tr('Discover'),
            subtitle: trf('{n} maps · nearest first', {'n': maps.length}),
            action: tr('See all'),
            onAction: () => DiscoverScreen.open(context),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: _SearchPill(onTap: () => DiscoverScreen.open(context)),
          ),
          const SizedBox(height: Space.m),
          SizedBox(
            height: 216,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              itemCount: math.min(maps.length, 8),
              separatorBuilder: (_, _) => const SizedBox(width: Space.m),
              itemBuilder: (_, i) => DiscoverCard(
                map: maps[i],
                width: 210,
                here: pos != null && maps[i].contains(pos.longitude, pos.latitude),
                onTap: () => showDiscoverMap(context, ref, maps[i]),
              ),
            ),
          ),
          _Section(title: tr('Camera'), subtitle: tr('Field photos with proof of time and place')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: _CameraCard(onTap: () => openTimestampCamera(context, ref)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, 0),
            child: Text(tr(kTaglineHome), textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: c.muted)),
          ),
        ]),
      ),
    );
  }
}

const kTaglineHome = 'Map the field. Read the land.';

class _Section extends StatelessWidget {
  const _Section({required this.title, this.subtitle, this.action, this.onAction});
  final String title;
  final String? subtitle, action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.m, Space.m),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
            if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: c.text2)),
          ]),
        ),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ]),
    );
  }
}

class _LocationChip extends StatelessWidget {
  const _LocationChip(this.hasFix);
  final bool hasFix;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: c.border)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(hasFix ? Icons.my_location : Icons.location_searching, size: 14, color: hasFix ? c.accent : c.muted),
        const SizedBox(width: 6),
        Text(hasFix ? tr('GPS on') : tr('No GPS'), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.text2)),
      ]),
    );
  }
}

// ------------------------------------------------------------------ hero carousel

class _Slide {
  const _Slide({this.image, this.art, this.icon, required this.kicker, required this.title, required this.action, required this.onTap});
  final String? image; // asset
  final Widget? art; // a background made for this card
  final IconData? icon;
  final String kicker, title, action;
  final VoidCallback onTap;
}

/// Auto-advancing cards (every 5 s, paused while touched and when the system asks for less motion).
/// Map images drift slowly (a gentle zoom and pan) under a frosted caption.
class _HeroCarousel extends StatefulWidget {
  const _HeroCarousel({required this.slides});
  final List<_Slide> slides;

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel> with SingleTickerProviderStateMixin {
  final _page = PageController(viewportFraction: 0.9);
  late final _drift = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat(reverse: true);
  Timer? _timer;
  int _index = 0;
  bool _held = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.of(context).disableAnimations;
    _timer?.cancel();
    if (still) {
      _drift.stop();
    } else {
      if (!_drift.isAnimating) _drift.repeat(reverse: true);
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (_held || !_page.hasClients || widget.slides.length < 2) return;
        _page.animateToPage((_index + 1) % widget.slides.length, duration: const Duration(milliseconds: 650), curve: Curves.easeInOutCubic);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _drift.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    return Column(children: [
      SizedBox(
        height: 236,
        child: Listener(
          onPointerDown: (_) => _held = true,
          onPointerUp: (_) => _held = false,
          onPointerCancel: (_) => _held = false,
          child: PageView.builder(
            controller: _page,
            itemCount: widget.slides.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) => AnimatedBuilder(
              animation: _page,
              builder: (_, child) {
                // the card beside the current one is slightly smaller: depth while swiping
                final d = _page.hasClients && _page.position.haveDimensions ? (_page.page! - i).abs().clamp(0.0, 1.0) : (i == _index ? 0.0 : 1.0);
                return Transform.scale(scale: 1 - d * 0.06, child: child);
              },
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: _SlideCard(slide: widget.slides[i], drift: _drift)),
            ),
          ),
        ),
      ),
      const SizedBox(height: Space.m),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < widget.slides.length; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == _index ? 22 : 7,
            height: 7,
            decoration: BoxDecoration(color: i == _index ? c.accent : c.border, borderRadius: BorderRadius.circular(4)),
          ),
      ]),
    ]);
  }
}

class _SlideCard extends StatelessWidget {
  const _SlideCard({required this.slide, required this.drift});
  final _Slide slide;
  final Animation<double> drift;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final img = slide.image;
    return Semantics(
      button: true,
      label: '${slide.kicker}. ${slide.title}. ${slide.action}',
      child: GestureDetector(
        onTap: slide.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(fit: StackFit.expand, children: [
            // background: the map itself drifting slowly, or a palette gradient with a large icon
            if (slide.art != null)
              slide.art!
            else if (img != null)
              AnimatedBuilder(
                animation: drift,
                builder: (_, child) {
                  final v = Curves.easeInOut.transform(drift.value);
                  return Transform.scale(scale: 1.08 + v * 0.10, alignment: Alignment(-0.6 + v * 1.2, -0.2 + v * 0.4), child: child);
                },
                child: Image.asset(img, fit: BoxFit.cover),
              )
            else
              DecoratedBox(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kForest, kPalm])),
                child: AnimatedBuilder(
                  animation: drift,
                  builder: (_, _) => CustomPaint(painter: _ContourPainter(drift.value)),
                ),
              ),
            if (slide.icon != null)
              Positioned(
                right: 18,
                top: 18,
                child: ClipOval(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      color: kForest.withValues(alpha: 0.35),
                      child: Icon(slide.icon, size: 28, color: kIvory),
                    ),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00173D2B), Color(0xB3173D2B)], stops: [0.35, 1]),
              ),
            ),
            // frosted caption
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                    decoration: BoxDecoration(
                      color: kForest.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: kIvory.withValues(alpha: 0.28)),
                    ),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(slide.kicker.toUpperCase(),
                              style: t.labelSmall?.copyWith(color: kHarvest, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                          const SizedBox(height: 2),
                          Text(slide.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: t.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700, height: 1.2)),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: kIvory, borderRadius: BorderRadius.circular(22)),
                        child: Text(slide.action, style: t.labelLarge?.copyWith(color: kForest, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Topographic contour lines that breathe slowly: the motif behind cards without a map image.
class _ContourPainter extends CustomPainter {
  _ContourPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = kSage.withValues(alpha: 0.35);
    final centre = Offset(size.width * (0.72 + 0.04 * math.sin(t * math.pi)), size.height * 0.45);
    for (var i = 1; i <= 9; i++) {
      final path = Path();
      final r = i * 26.0 + 6 * math.sin(t * math.pi * 2 + i);
      for (var a = 0.0; a <= math.pi * 2 + 0.01; a += math.pi / 36) {
        final wobble = 1 + 0.12 * math.sin(a * 3 + i * 0.7 + t * math.pi) + 0.06 * math.cos(a * 5 - i);
        final pt = centre + Offset(math.cos(a) * r * wobble * 1.4, math.sin(a) * r * wobble);
        a == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_ContourPainter old) => old.t != t;
}

// ------------------------------------------------------------------ sections

/// A basemap with a live preview tile of the area around the user (or Bontang).
class _BasemapTile extends StatelessWidget {
  const _BasemapTile({required this.def, required this.lon, required this.lat, required this.onTap});
  final BasemapDef def;
  final double lon, lat;
  final VoidCallback onTap;

  String? get _previewUrl {
    final tiles = def.tiles;
    if (tiles == null || def.kind != BasemapKind.raster) return null;
    final z = math.min(11, def.maxZoom);
    final n = 1 << z;
    final x = ((lon + 180) / 360 * n).floor();
    final r = lat * math.pi / 180;
    final y = ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n).floor();
    return tiles.replaceAll('{z}', '$z').replaceAll('{x}', '$x').replaceAll('{y}', '$y');
  }

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    final url = _previewUrl;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: [kPalm.withValues(alpha: 0.8), kSage])),
      child: Center(child: Icon(def.kind == BasemapKind.hillshade ? Icons.terrain_outlined : Icons.map_outlined, color: kIvory, size: 34)),
    );
    return SizedBox(
      width: 112,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: 112,
                height: 92,
                foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: c.border)),
                child: def.kind == BasemapKind.hillshade && def.tiles != null
                    ? _LiveMap(_LiveTiles(def.tiles!, lon, lat, 10, shaded: true), fallback: fallback)
                    : url == null
                    ? fallback
                    : Image.network(url, fit: BoxFit.cover, headers: const {'User-Agent': 'WanoMaps (mobile GIS app)'},
                        errorBuilder: (_, _, _) => fallback,
                        loadingBuilder: (_, child, p) => p == null ? child : ColoredBox(color: c.bg2)),
              ),
            ),
            const SizedBox(height: 6),
            Text(tr(def.name.replaceAll(RegExp(r' \(.*\)'), '')), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: t.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    return Material(
      color: c.surface,
      shape: StadiumBorder(side: BorderSide(color: c.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Icon(Icons.search, color: c.muted),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('Search a place or map, e.g. Bontang'), style: TextStyle(color: c.muted))),
            Icon(Icons.map_outlined, color: c.accent, size: 20),
          ]),
        ),
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: kForest,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: kHarvest, borderRadius: BorderRadius.circular(18)),
              child: const Icon(Icons.photo_camera_outlined, color: kForest, size: 28),
            ),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Timestamp camera'), style: t.titleMedium?.copyWith(color: kIvory, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(tr('Date, time, coordinates and place printed on the photo; saved as a marker'),
                    style: t.bodySmall?.copyWith(color: kIvory.withValues(alpha: 0.8))),
              ]),
            ),
            const Icon(Icons.chevron_right, color: kIvory),
          ]),
        ),
      ),
    );
  }
}

const _s2 = 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2023_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg';
const _topo = 'https://tile.opentopomap.org/{z}/{x}/{y}.png';
const _terrain = 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png';

/// Which online tiles a card shows: an XYZ template around [lon]/[lat] at zoom [z]
/// ([shaded]: Terrarium elevation drawn as relief).
class _LiveTiles {
  const _LiveTiles(this.template, this.lon, this.lat, this.z, {this.shaded = false});
  final String template;
  final double lon, lat;
  final int z;
  final bool shaded;
}

/// A 3 × 3 block of web-map tiles centred on a point, covering its box. Tiles that fail (offline)
/// leave [fallback] (or a palette gradient) showing.
class _LiveMap extends StatelessWidget {
  const _LiveMap(this.t, {this.fallback});
  final _LiveTiles t;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final n = 1 << t.z;
    final cx = ((t.lon + 180) / 360 * n).floor();
    final r = t.lat * math.pi / 180;
    final cy = ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n).floor();
    String url(int x, int y) => t.template.replaceAll('{z}', '${t.z}').replaceAll('{x}', '${x % n}').replaceAll('{y}', '$y');
    Widget tile(int x, int y) => SizedBox.square(
          dimension: 256,
          child: t.shaded
              ? FutureBuilder(
                  future: shadedTerrainTile(url(x, y)),
                  builder: (_, s) => s.data == null ? const SizedBox() : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
                )
              : Image.network(url(x, y), fit: BoxFit.cover, headers: const {'User-Agent': 'WanoMaps (mobile GIS app)'},
                  errorBuilder: (_, _, _) => const SizedBox()),
        );
    return Stack(fit: StackFit.expand, children: [
      fallback ?? const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [kForest, kPalm]))),
      ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var dy = -1; dy <= 1; dy++)
              Row(mainAxisSize: MainAxisSize.min, children: [for (var dx = -1; dx <= 1; dx++) tile(cx + dx, (cy + dy).clamp(0, n - 1))]),
          ]),
        ),
      ),
    ]);
  }
}

const _osm = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Discover card: three of the ready-made maps, fanned out like sheets on a table.
class _DiscoverArt extends StatelessWidget {
  const _DiscoverArt(this.thumbs);
  final List<String> thumbs;

  @override
  Widget build(BuildContext context) {
    Widget sheet(String a, double turn, Alignment at) => Align(
          alignment: at,
          child: FractionallySizedBox(
            widthFactor: 0.5,
            child: Transform.rotate(
              angle: turn,
              child: AspectRatio(
                aspectRatio: 1.414,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: kIvory, width: 3),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 6))],
                  ),
                  child: Image.asset(a, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        );
    final at = const [Alignment(-0.95, -0.55), Alignment(0.95, -0.55), Alignment(0, -0.85)];
    final turn = const [-0.12, 0.12, 0.0];
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kForest, kPalm])),
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _ContourPainter(0.3)),
        for (var i = 0; i < thumbs.length && i < 3; i++) sheet(thumbs[i], turn[i], at[i]),
      ]),
    );
  }
}

/// Camera card: a viewfinder with the stamp the photo will carry (the real time and GPS fix).
class _CameraArt extends StatelessWidget {
  const _CameraArt({this.lon, this.lat});
  final double? lon, lat;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final where = lat == null || lon == null
        ? tr('Waiting for GPS')
        : '${lat!.abs().toStringAsFixed(5)}° ${lat! < 0 ? 'S' : 'N'}  ${lon!.abs().toStringAsFixed(5)}° ${lon! < 0 ? 'W' : 'E'}';
    const mono = TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 12, height: 1.35, shadows: [Shadow(blurRadius: 4)]);
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF22302A), kForest])),
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _ViewfinderPainter()),
        Positioned(
          left: 22,
          top: 22,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(8)),
            child: Text('${two(now.day)}/${two(now.month)}/${now.year}  ${two(now.hour)}:${two(now.minute)}\n$where', style: mono),
          ),
        ),
      ]),
    );
  }
}

/// Corner brackets, rule-of-thirds lines and a focus square.
class _ViewfinderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height * 0.62; // the caption covers the lower part
    final thin = Paint()
      ..color = kIvory.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (final f in [1 / 3, 2 / 3]) {
      canvas.drawLine(Offset(w * f, 12), Offset(w * f, h), thin);
      canvas.drawLine(Offset(12, h * f), Offset(w - 12, h * f), thin);
    }
    final bold = Paint()
      ..color = kIvory.withValues(alpha: 0.85)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const m = 12.0, k = 26.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (w - m, m, -1.0, 1.0), (m, h, 1.0, -1.0), (w - m, h, -1.0, -1.0)]) {
      canvas.drawPath(Path()..moveTo(x, y + dy * k)..lineTo(x, y)..lineTo(x + dx * k, y), bold);
    }
    final c = Offset(w / 2, h / 2);
    canvas.drawRect(Rect.fromCenter(center: c, width: 54, height: 54), bold..color = kHarvest..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_ViewfinderPainter old) => false;
}

/// Basemap card: the same place as street, satellite, terrain and topographic map, side by side.
class _BasemapArt extends StatelessWidget {
  const _BasemapArt({required this.lon, required this.lat});
  final double lon, lat;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget strip(_LiveTiles tiles, String label) => Expanded(
          child: Stack(fit: StackFit.expand, children: [
            _LiveMap(tiles),
            Positioned(
              top: 14,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: kForest.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(10)),
                  child: Text(label, maxLines: 1, style: t.labelSmall?.copyWith(color: kIvory, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ]),
        );
    const gap = SizedBox(width: 2, child: ColoredBox(color: kIvory));
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      strip(_LiveTiles(_osm, lon, lat, 12), tr('Street')),
      gap,
      strip(_LiveTiles(_s2, lon, lat, 12), tr('Satellite')),
      gap,
      strip(_LiveTiles(_terrain, lon, lat, 10, shaded: true), tr('Terrain')),
      gap,
      strip(_LiveTiles(_topo, lon, lat, 11), tr('Topo')),
    ]);
  }
}
