import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../account/account.dart' show kMemberBasemaps;
import '../account/account_screen.dart' show requireMember;
import '../discover/discover.dart';
import '../discover/discover_screen.dart';
import '../gps/location.dart';
import '../intel/intel_controller.dart';
import '../map/basemaps.dart';
import '../map/hillshade_preview.dart';
import '../userdata/timestamp_camera.dart';
import 'brand.dart';
import 'i18n.dart';
import 'settings.dart';
import 'theme.dart';

/// Tabs of the app shell, in navigation-bar order.
const kTabHome = 0, kTabMap = 1, kTabWeather = 2, kTabWorkspace = 3, kTabSettings = 4;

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

    // fire: straight to the map with hotspots switched on, nothing to look for
    void openFire() {
      ref.read(intelProvider.notifier).setActive('firms', true);
      ref.read(currentTabProvider.notifier).state = kTabMap;
    }

    // land and water: Map intelligence, where those layers are chosen
    void openIntel() {
      ref.read(currentTabProvider.notifier).state = kTabMap;
      ref.read(intelRequestProvider.notifier).state++;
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
        art: const _FireArt(),
        kicker: tr('Fire hotspots'),
        title: tr('See active fires from NASA satellites around you'),
        action: tr('View'),
        onTap: openFire,
      ),
      _Slide(
        icon: Icons.photo_camera_outlined,
        art: _CameraArt(lon: pos?.longitude, lat: pos?.latitude),
        kicker: tr('Camera'),
        title: tr('Every photo shows when and where it was taken'),
        action: tr('Take a photo'),
        onTap: () => openTimestampCamera(context, ref),
      ),
      _Slide(
        art: const _WeatherArt(),
        kicker: tr('Weather & rain'),
        title: tr('Forecast, rain now and monthly rainfall for any spot'),
        action: tr('Check'),
        onTap: () => ref.read(currentTabProvider.notifier).state = kTabWeather,
      ),
      _Slide(
        art: const _LandArt(),
        kicker: tr('Land & water'),
        title: tr('Land cover, surface water and flood hazard in one tap'),
        action: tr('Explore'),
        onTap: openIntel,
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
/// Repeats 0→1 for card art; stands still when the system asks for less motion.
class _Loop extends StatefulWidget {
  const _Loop({required this.seconds, required this.builder});
  final int seconds;
  final Widget Function(double t) builder;

  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Duration(seconds: widget.seconds));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.of(context).disableAnimations ? _c.stop() : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (_, _) => widget.builder(_c.value));
}

/// Small frosted label at the top left of a card: where the data comes from.
class _SourceChip extends StatelessWidget {
  const _SourceChip(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Positioned(
        left: 18,
        top: 18,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kIvory.withValues(alpha: 0.25)),
          ),
          child: Text(text, style: const TextStyle(color: kIvory, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.3)),
        ),
      );
}

/// Camera card: a photo of a landscape with the stamp the camera puts on it (the real date, time and
/// position), framed by a viewfinder whose focus square breathes.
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
    const num = [FontFeature.tabularFigures()];
    return Stack(fit: StackFit.expand, children: [
      CustomPaint(painter: _LandscapePainter()),
      _Loop(seconds: 3, builder: (t) => CustomPaint(painter: _ViewfinderPainter(t))),
      // the same stamp card the camera puts on the photo
      Positioned(
        left: 22,
        top: 22,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
          decoration: BoxDecoration(
            color: kForest.withValues(alpha: 0.80),
            borderRadius: BorderRadius.circular(8),
            border: const Border(left: BorderSide(color: kHarvest, width: 3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('WANOMAPS', style: TextStyle(color: kHarvest, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
            const SizedBox(height: 2),
            Text('${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}',
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: num)),
            Text(where, style: TextStyle(color: kIvory.withValues(alpha: 0.88), fontSize: 11, fontFeatures: num)),
          ]),
        ),
      ),
    ]);
  }
}

/// A dawn landscape: sky, low sun, three ranges of hills and a few trees.
class _LandscapePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size,
        Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6E8FA0), Color(0xFFE9C98A), Color(0xFF527A45)], stops: [0, 0.42, 0.75]).createShader(Offset.zero & size));
    final sun = Offset(w * 0.68, h * 0.40);
    canvas.drawCircle(sun, 60, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFF1C9).withValues(alpha: 0.9), const Color(0x00FFF1C9)]).createShader(Rect.fromCircle(center: sun, radius: 60)));
    canvas.drawCircle(sun, 15, Paint()..color = const Color(0xFFFFF6DC));
    Path hills(double base, double amp, double phase) {
      final p = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w; x += 8) {
        p.lineTo(x, h * base - amp * math.sin(x / w * math.pi * 2.2 + phase) - amp * 0.4 * math.sin(x / w * math.pi * 5 + phase * 2));
      }
      return p
        ..lineTo(w, h)
        ..close();
    }

    canvas.drawPath(hills(0.50, 14, 0.6), Paint()..color = kSage);
    canvas.drawPath(hills(0.58, 12, 2.1), Paint()..color = kPalm);
    canvas.drawPath(hills(0.66, 10, 4.0), Paint()..color = const Color(0xFF2F5A3A));
    final tree = Paint()..color = kForest;
    for (final (fx, s) in [(0.12, 1.0), (0.19, 0.75), (0.84, 0.9), (0.91, 0.65)]) {
      final x = w * fx, y = h * 0.64;
      canvas.drawRect(Rect.fromLTWH(x - 1.5, y - 10 * s, 3, 12 * s), tree);
      canvas.drawCircle(Offset(x, y - 16 * s), 9 * s, tree);
    }
  }

  @override
  bool shouldRepaint(_LandscapePainter old) => false;
}

/// Corner brackets, rule-of-thirds lines and a focus square that breathes ([t] 0→1).
class _ViewfinderPainter extends CustomPainter {
  _ViewfinderPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height * 0.62; // the caption covers the lower part
    final thin = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    for (final f in [1 / 3, 2 / 3]) {
      canvas.drawLine(Offset(w * f, 12), Offset(w * f, h), thin);
      canvas.drawLine(Offset(12, h * f), Offset(w - 12, h * f), thin);
    }
    final bold = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const m = 12.0, k = 26.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (w - m, m, -1.0, 1.0), (m, h, 1.0, -1.0), (w - m, h, -1.0, -1.0)]) {
      canvas.drawPath(Path()..moveTo(x, y + dy * k)..lineTo(x, y)..lineTo(x + dx * k, y), bold);
    }
    final side = 46 + 8 * math.sin(t * math.pi * 2);
    final c = Offset(w * 0.66, h * 0.62);
    canvas.drawRect(Rect.fromCenter(center: c, width: side, height: side), bold..color = kHarvest..strokeWidth = 2);
    canvas.drawCircle(c, 2.5, Paint()..color = kHarvest);
  }

  @override
  bool shouldRepaint(_ViewfinderPainter old) => old.t != t;
}

/// Fire hotspot card: an illustrated night map with a radar sweep; hotspots light up as the beam passes
/// and fade again. Illustration only: the dots are not real detections.
class _FireArt extends StatelessWidget {
  const _FireArt();

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        _Loop(seconds: 4, builder: (t) => CustomPaint(painter: _RadarPainter(t))),
        _SourceChip(tr('NASA FIRMS satellites')),
      ]);
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.t);
  final double t;
  // hotspot positions as fractions of the upper (visible) part of the card, with their angle from the centre
  static final _spots = () {
    final r = math.Random(11);
    return [for (var i = 0; i < 14; i++) Offset(0.42 + r.nextDouble() * 0.54, 0.08 + r.nextDouble() * 0.52)];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size,
        Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF14211B), Color(0xFF1E2B22), Color(0xFF2A1A10)]).createShader(Offset.zero & size));
    // the map: sea on the right, a coast, rivers and roads, faint grid
    final coast = Path()..moveTo(w * 0.80, 0);
    for (var y = 0.0; y <= h; y += 10) {
      coast.lineTo(w * (0.80 + 0.05 * math.sin(y / 34) + 0.03 * math.sin(y / 11)), y);
    }
    final sea = Path.from(coast)
      ..lineTo(w, h)
      ..lineTo(w, 0)
      ..close();
    canvas.drawPath(sea, Paint()..color = const Color(0xFF16323F));
    canvas.drawPath(coast, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = const Color(0xFF6FA3B5).withValues(alpha: 0.6));
    final river = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0xFF3F8FB0).withValues(alpha: 0.55);
    for (final (y0, k) in [(0.22, 1.0), (0.48, -0.7)]) {
      final p = Path()..moveTo(0, h * y0);
      for (var x = 0.0; x <= w * 0.80; x += 8) {
        p.lineTo(x, h * y0 + 10 * k * math.sin(x / 40) + 4 * math.sin(x / 13));
      }
      canvas.drawPath(p, river);
    }
    final road = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFC6A45A).withValues(alpha: 0.35);
    canvas.drawPath(Path()..moveTo(w * 0.05, h * 0.62)..quadraticBezierTo(w * 0.40, h * 0.30, w * 0.78, h * 0.12), road);
    canvas.drawPath(Path()..moveTo(w * 0.30, 0)..quadraticBezierTo(w * 0.35, h * 0.35, w * 0.62, h * 0.64), road);
    final grid = Paint()
      ..color = kIvory.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    for (var x = 0.0; x < w; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), grid);
    }
    for (var y = 0.0; y < h; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    // radar: rings and a rotating beam with a fading tail
    final c = Offset(w * 0.68, h * 0.32), radius = w * 0.42;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFFFF8A3D).withValues(alpha: 0.18);
    for (final f in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(c, radius * f, ring);
    }
    final angle = t * math.pi * 2;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    canvas.drawCircle(
        Offset.zero,
        radius,
        Paint()
          ..shader = SweepGradient(
            startAngle: -0.9,
            endAngle: 0,
            colors: [const Color(0x00FF8A3D), const Color(0xFFFF8A3D).withValues(alpha: 0.35)],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius)));
    canvas.drawLine(Offset.zero, Offset(radius, 0), Paint()..color = const Color(0xFFFFB27A)..strokeWidth = 1.6);
    canvas.restore();
    // hotspots: bright just after the beam passes, then fade out
    for (final s in _spots) {
      final p = Offset(w * s.dx, h * s.dy);
      final d = p - c;
      if (d.distance > radius) continue;
      final since = ((angle - math.atan2(d.dy, d.dx)) % (math.pi * 2)) / (math.pi * 2); // 0 = beam just passed
      final a = math.max(0.0, 1 - since * 1.6);
      if (a <= 0) continue;
      canvas.drawCircle(p, 9 * a + 2, Paint()..color = const Color(0xFFFF5A1F).withValues(alpha: 0.25 * a));
      canvas.drawCircle(p, 3.2, Paint()..color = Color.lerp(const Color(0xFFFF5A1F), const Color(0xFFFFE08A), a)!.withValues(alpha: a));
    }
    canvas.drawCircle(c, 3, Paint()..color = const Color(0xFFFFB27A));
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.t != t;
}

/// Weather card: the sky turns from sunshine to a thunderstorm with rain and lightning, and back.
class _WeatherArt extends StatelessWidget {
  const _WeatherArt();

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        _Loop(seconds: 9, builder: (t) => CustomPaint(painter: _SkyPainter(t))),
        const _SourceChip('Open-Meteo · CAMS'),
      ]);
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.t);
  final double t;

  // 0 = sunny, 1 = storm: sunny until 0.25, storm builds to 0.40, storm until 0.80, clears by 0.95
  double get _storm {
    double ease(double x) => Curves.easeInOut.transform(x.clamp(0.0, 1.0));
    if (t < 0.25) return 0;
    if (t < 0.40) return ease((t - 0.25) / 0.15);
    if (t < 0.80) return 1;
    return 1 - ease((t - 0.80) / 0.15);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, s = _storm;
    final top = Color.lerp(const Color(0xFF4A90B8), const Color(0xFF26293A), s)!;
    final mid = Color.lerp(const Color(0xFFE8C77E), const Color(0xFF3A4652), s)!;
    canvas.drawRect(Offset.zero & size,
        Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, mid, kForest], stops: const [0, 0.45, 0.8]).createShader(Offset.zero & size));
    // sun with turning rays, fading behind the clouds
    final sun = Offset(w * 0.72, h * 0.26);
    if (s < 1) {
      final a = 1 - s;
      canvas.drawCircle(sun, 46, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFE7A3).withValues(alpha: 0.8 * a), const Color(0x00FFE7A3)]).createShader(Rect.fromCircle(center: sun, radius: 46)));
      final ray = Paint()
        ..color = const Color(0xFFFFD27A).withValues(alpha: a)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 10; i++) {
        final an = i * math.pi / 5 + t * math.pi * 2;
        canvas.drawLine(sun + Offset(math.cos(an), math.sin(an)) * 24, sun + Offset(math.cos(an), math.sin(an)) * 32, ray);
      }
      canvas.drawCircle(sun, 18, Paint()..color = const Color(0xFFFFD27A).withValues(alpha: a));
    }
    // clouds roll in from the right
    void cloud(Offset c, double k, Color col) {
      final p = Paint()..color = col;
      canvas.drawCircle(c + Offset(-22 * k, 6 * k), 16 * k, p);
      canvas.drawCircle(c, 22 * k, p);
      canvas.drawCircle(c + Offset(24 * k, 4 * k), 18 * k, p);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx - 38 * k, c.dy, 80 * k, 22 * k), Radius.circular(11 * k)), p);
    }

    final shift = (1 - s) * w * 0.6;
    final grey = Color.lerp(const Color(0xFFEFF3F5), const Color(0xFF5E6672), s)!;
    cloud(Offset(w * 0.62 + shift, h * 0.24), 1.15, grey.withValues(alpha: 0.95 * s));
    cloud(Offset(w * 0.84 + shift, h * 0.16), 0.85, Color.lerp(grey, Colors.black, 0.15)!.withValues(alpha: 0.9 * s));
    // rain while the storm is on
    if (s > 0.6) {
      final rain = Paint()
        ..color = const Color(0xFFBFE3F5).withValues(alpha: 0.6 * (s - 0.6) / 0.4)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      final rnd = math.Random(5);
      for (var i = 0; i < 34; i++) {
        final x = w * (0.45 + rnd.nextDouble() * 0.5);
        final y = h * 0.34 + ((rnd.nextDouble() + t * 9) % 1) * h * 0.32;
        canvas.drawLine(Offset(x, y), Offset(x - 4, y + 10), rain);
      }
    }
    // lightning: two quick strikes in the storm, with a flash over the sky
    for (final at in [0.52, 0.68]) {
      final f = (t - at) / 0.035;
      if (f < 0 || f > 1) continue;
      final a = 1 - f;
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: 0.28 * a));
      final x0 = w * (at == 0.52 ? 0.60 : 0.80), y0 = h * 0.30;
      final bolt = Path()
        ..moveTo(x0, y0)
        ..lineTo(x0 - 10, y0 + 22)
        ..lineTo(x0 + 2, y0 + 22)
        ..lineTo(x0 - 12, y0 + 52);
      canvas.drawPath(bolt, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round..color = const Color(0xFFFFF4B0).withValues(alpha: a));
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => old.t != t;
}

/// Land card: a mosaic of land cover classes, with a slow light passing over it.
class _LandArt extends StatelessWidget {
  const _LandArt();

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        _Loop(seconds: 6, builder: (t) => CustomPaint(painter: _MosaicPainter(t))),
        const _SourceChip('Sentinel-2 10 m · JRC'),
      ]);
}

class _MosaicPainter extends CustomPainter {
  _MosaicPainter(this.t);
  final double t;
  // forest, trees, crops, grass, built-up, bare, water: the usual land cover colours
  static const _classes = [Color(0xFF397D49), Color(0xFF2E6B3C), Color(0xFFE49635), Color(0xFF88B053), Color(0xFFC4281B), Color(0xFFA59B8F), Color(0xFF419BDF)];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = kForest);
    const cell = 18.0;
    final rnd = math.Random(3);
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        // a river running across, then mostly forest with patches of other classes
        final river = (y - (size.height * 0.36 + 18 * math.sin(x / 60))).abs() < cell * 0.7;
        final r = rnd.nextDouble();
        final col = river ? _classes[6] : _classes[r < 0.45 ? 0 : r < 0.62 ? 1 : r < 0.78 ? 2 : r < 0.9 ? 3 : r < 0.96 ? 5 : 4];
        final glow = math.max(0.0, 1 - ((x / size.width) - (t * 1.6 - 0.3)).abs() * 5);
        canvas.drawRect(Rect.fromLTWH(x + 1, y + 1, cell - 2, cell - 2), Paint()..color = Color.lerp(col, Colors.white, glow * 0.25)!);
      }
    }
  }

  @override
  bool shouldRepaint(_MosaicPainter old) => old.t != t;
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
