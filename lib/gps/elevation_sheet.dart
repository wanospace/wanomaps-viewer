import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../app/i18n.dart';
import '../geo/elevation.dart';
import '../geo/geodesy.dart';
import '../userdata/track.dart';

String _m(double v) => '${v.round()} m';

/// Height profile of a saved track: ground height from the elevation model, and the phone's GPS
/// altitude as a second line where it was recorded.
Future<void> showElevationSheet(BuildContext context, Track track) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ElevationSheet(track: track),
    );

class _ElevationSheet extends StatefulWidget {
  const _ElevationSheet({required this.track});
  final Track track;

  @override
  State<_ElevationSheet> createState() => _ElevationSheetState();
}

class _ElevationSheetState extends State<_ElevationSheet> {
  late final Future<List<ProfilePoint>> _f = _load();

  Future<List<ProfilePoint>> _load() async {
    final dir = await getApplicationCacheDirectory();
    final pts = [for (final p in widget.track.points()) (lon: p.lon, lat: p.lat, alt: p.alt)];
    return trackProfile(pts, DemSampler('${dir.path}/dem'));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: FutureBuilder<List<ProfilePoint>>(
        future: _f,
        builder: (_, snap) {
          final head = [
            Text(tr('Elevation profile'), style: t.titleLarge),
            Text(widget.track.name, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 12),
          ];
          if (snap.connectionState != ConnectionState.done) {
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              ...head,
              Row(children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text(tr('Reading ground heights…')),
              ]),
              const SizedBox(height: 24),
            ]);
          }
          final pts = snap.data ?? const <ProfilePoint>[];
          final ground = Climb(pts.map((p) => p.ground));
          final gps = Climb(pts.map((p) => p.gps), threshold: 5);
          Widget stat(String k, String v) => Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(v, style: t.titleMedium),
                  Text(k, style: t.bodySmall),
                ]),
              );
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            ...head,
            if (snap.hasError && !ground.hasData)
              Text(tr('Could not read ground heights (no connection?). The GPS altitude is shown where recorded.'),
                  style: TextStyle(color: scheme.error)),
            if (ground.hasData) ...[
              Row(children: [
                stat(tr('Lowest'), _m(ground.min!)),
                stat(tr('Highest'), _m(ground.max!)),
                stat(tr('Climb'), '↑ ${_m(ground.ascent)}'),
                stat(tr('Descent'), '↓ ${_m(ground.descent)}'),
              ]),
              const SizedBox(height: 12),
            ],
            SizedBox(
              height: 190,
              width: double.infinity,
              child: CustomPaint(painter: _ProfilePainter(pts, scheme, Theme.of(context).textTheme.bodySmall!)),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 16, runSpacing: 4, children: [
              _Key(color: scheme.primary, label: tr('Ground (elevation model)')),
              if (gps.hasData) _Key(color: const Color(0xFFD81B60), label: tr('GPS altitude'), dashed: true),
            ]),
            const SizedBox(height: 10),
            Text(
              [
                tr('Ground height from the SRTM elevation model (~30 m); in forest and plantations it can include part of the tree height.'),
                if (gps.hasData)
                  trf('GPS altitude: lowest {min}, highest {max}, climb {up}. Phone GPS height is less precise than position and is measured from the WGS 84 ellipsoid, so it can differ by tens of metres from height above sea level.',
                      {'min': _m(gps.min!), 'max': _m(gps.max!), 'up': _m(gps.ascent)}),
                trf('Distance {d}.', {'d': formatDistance(pts.isEmpty ? 0 : pts.last.distance)}),
              ].join(' '),
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ]);
        },
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.label, this.dashed = false});
  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 18, height: dashed ? 2 : 3, color: color),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ]);
}

class _ProfilePainter extends CustomPainter {
  _ProfilePainter(this.pts, this.scheme, this.text);
  final List<ProfilePoint> pts;
  final ColorScheme scheme;
  final TextStyle text;

  @override
  void paint(Canvas canvas, Size size) {
    final hs = [for (final p in pts) ...[?p.ground, ?p.gps]];
    if (pts.length < 2 || hs.isEmpty) return;
    var lo = hs.reduce(math.min), hi = hs.reduce(math.max);
    if (hi - lo < 20) {
      final mid = (hi + lo) / 2;
      lo = mid - 10;
      hi = mid + 10;
    }
    final pad = (hi - lo) * 0.08;
    lo -= pad;
    hi += pad;
    const left = 44.0, bottom = 18.0;
    final w = size.width - left, h = size.height - bottom;
    final total = pts.last.distance <= 0 ? 1.0 : pts.last.distance;
    Offset at(double d, double v) => Offset(left + d / total * w, (hi - v) / (hi - lo) * h);

    final grid = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.6)
      ..strokeWidth = 0.6;
    void label(String s, Offset o, {bool right = false}) {
      final tp = TextPainter(text: TextSpan(text: s, style: text.copyWith(fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, right ? o - Offset(tp.width, tp.height / 2) : o);
    }

    for (var i = 0; i <= 3; i++) {
      final v = lo + (hi - lo) * i / 3;
      final y = (hi - v) / (hi - lo) * h;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      label('${v.round()} m', Offset(left - 4, y), right: true);
    }
    label(formatDistance(0), Offset(left, h + 3));
    final endLabel = formatDistance(total);
    final tp = TextPainter(text: TextSpan(text: endLabel, style: text.copyWith(fontSize: 10)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset(size.width - tp.width, h + 3));

    // ground: filled area
    final ground = Path();
    var started = false;
    double? lastD;
    for (final p in pts) {
      if (p.ground == null) continue;
      final o = at(p.distance, p.ground!);
      if (!started) {
        ground.moveTo(o.dx, h);
        ground.lineTo(o.dx, o.dy);
        started = true;
      } else {
        ground.lineTo(o.dx, o.dy);
      }
      lastD = p.distance;
    }
    if (started) {
      final line = Path.from(ground);
      ground
        ..lineTo(at(lastD!, lo).dx, h)
        ..close();
      canvas.drawPath(ground, Paint()..color = scheme.primary.withValues(alpha: 0.18));
      canvas.drawPath(
          line,
          Paint()
            ..color = scheme.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }

    // GPS altitude: thin line
    final gps = Path();
    var on = false;
    for (final p in pts) {
      if (p.gps == null) {
        on = false;
        continue;
      }
      final o = at(p.distance, p.gps!);
      on ? gps.lineTo(o.dx, o.dy) : gps.moveTo(o.dx, o.dy);
      on = true;
    }
    canvas.drawPath(
        gps,
        Paint()
          ..color = const Color(0xFFD81B60)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(_ProfilePainter old) => old.pts != pts;
}
