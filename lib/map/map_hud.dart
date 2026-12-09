import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../geo/geodesy.dart';
import '../print/print_geometry.dart' show scaleText, screenScale;

/// Live camera state, updated on every camera move without rebuilding the map widget.
class CameraState {
  const CameraState({this.lat = 0, this.lon = 0, this.zoom = 0, this.bearing = 0});
  final double lat, lon, zoom, bearing;
}

/// Compass: the needle shows north.
/// First tap: north up. Tap again while north is up: the map turns with the phone (heading up).
/// Tap once more: back to north up.
class CompassButton extends StatelessWidget {
  const CompassButton({super.key, required this.camera, required this.onPressed, this.headingUp = false, this.after = const []});
  final ValueNotifier<CameraState> camera;
  final VoidCallback onPressed;
  final bool headingUp;
  final List<MapControl> after; // more controls drawn in the same group, under the compass

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CameraState>(
        valueListenable: camera,
        builder: (_, c, _) => MapControlGroup([
          MapControl(
            active: headingUp,
            tooltip: headingUp
                ? tr('Map turns with the phone (tap for north up)')
                : c.bearing.abs() < 0.5
                    ? tr('North up (tap to turn the map with the phone)')
                    : trf('Reset to north ({deg}°)', {'deg': c.bearing.round()}),
            onPressed: onPressed,
            icon: Transform.rotate(
              angle: -c.bearing * math.pi / 180,
              child: CustomPaint(size: const Size(24, 24), painter: _NeedlePainter(Theme.of(context).colorScheme.onSurface)),
            ),
          ),
          ...after,
        ]),
      );
}

class _NeedlePainter extends CustomPainter {
  _NeedlePainter(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height / 2);
    final north = Path()
      ..moveTo(c.dx, 1)
      ..lineTo(c.dx + 5, c.dy)
      ..lineTo(c.dx - 5, c.dy)
      ..close();
    final south = Path()
      ..moveTo(c.dx, s.height - 1)
      ..lineTo(c.dx + 5, c.dy)
      ..lineTo(c.dx - 5, c.dy)
      ..close();
    canvas.drawPath(north, Paint()..color = const Color(0xFFE53935));
    canvas.drawPath(south, Paint()..color = ink.withValues(alpha: 0.55));
    canvas.drawCircle(c, 2, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_NeedlePainter old) => old.ink != ink;
}

/// Scale bar with a "nice" length (1-2-5 steps), max ~100 logical px.
class ScaleBar extends StatelessWidget {
  const ScaleBar({super.key, required this.camera, this.onScaleTap});
  final ValueNotifier<CameraState> camera;
  final VoidCallback? onScaleTap; // tap the 1:n to type a scale

  static (double meters, double px) niceLength(double mpp, {double maxPx = 100}) {
    final maxM = mpp * maxPx;
    final pow10 = math.pow(10, (math.log(maxM) / math.ln10).floor()).toDouble();
    final step = [5, 2, 1].map((f) => f * pow10).firstWhere((v) => v <= maxM, orElse: () => pow10);
    return (step, step / mpp);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CameraState>(
        valueListenable: camera,
        builder: (context, c, _) {
          final mpp = metersPerPixel(c.lat, c.zoom);
          if (!mpp.isFinite || mpp <= 0) return const SizedBox.shrink();
          final (m, px) = niceLength(mpp);
          const ink = Color(0xFF111827); // drawn on the map, not on a panel: same dark ink in light and dark theme
          final ratio = Semantics(
            button: onScaleTap != null,
            label: tr('Map scale'),
            child: GestureDetector(
              onTap: onScaleTap,
              child: Padding(
                padding: const EdgeInsets.only(top: 4), // easier to hit
                child: _halo(Text(scaleText(screenScale(mpp)),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink, decoration: onScaleTap == null ? null : TextDecoration.underline))),
              ),
            ),
          );
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ratio,
            const SizedBox(height: 2),
            _halo(Text(m >= 1000 ? '${(m / 1000).toStringAsFixed(m >= 10000 ? 0 : (m % 1000 == 0 ? 0 : 1))} km' : '${m.round()} m',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: ink))),
            Container(
              width: px,
              height: 6,
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: ink, width: 2), right: BorderSide(color: ink, width: 2), bottom: BorderSide(color: ink, width: 2)),
                color: Colors.white.withValues(alpha: 0.5),
              ),
            ),
          ]);
        },
      );

  Widget _halo(Widget child) => DecoratedBox(
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(3)),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: child),
      );
}

/// Fixed crosshair at the centre of the map widget. It never moves with the map; the coordinate
/// under it is the camera target.
class Crosshair extends StatelessWidget {
  const Crosshair({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Center(child: CustomPaint(size: const Size(44, 44), painter: _CrosshairPainter())),
      );
}

class _CrosshairPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height / 2);
    void cross(Paint p) {
      for (final (a, b) in [
        (Offset(c.dx, 0), Offset(c.dx, c.dy - 5)),
        (Offset(c.dx, c.dy + 5), Offset(c.dx, s.height)),
        (Offset(0, c.dy), Offset(c.dx - 5, c.dy)),
        (Offset(c.dx + 5, c.dy), Offset(s.width, c.dy)),
      ]) {
        canvas.drawLine(a, b, p);
      }
    }

    cross(Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round);
    cross(Paint()
      ..color = const Color(0xFF111827)
      ..strokeWidth = 1.6);
    canvas.drawCircle(c, 2.2, Paint()..color = const Color(0xFFE53935));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small round floating map button.
class MapRoundButton extends StatelessWidget {
  const MapRoundButton({super.key, required this.child, required this.tooltip, required this.onPressed, this.active = false});
  final Widget child;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: active ? s.primaryContainer : s.surface,
        shape: CircleBorder(side: BorderSide(color: s.outlineVariant)),
        elevation: 1,
        child: Tooltip(
          message: tooltip,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(width: 44, height: 44, child: Center(child: IconTheme(data: IconThemeData(color: active ? s.onPrimaryContainer : s.onSurface, size: 22), child: child))),
          ),
        ),
      ),
    );
  }
}

/// Status pill (offline, GPS state, recording, active data layers): flat surface, hairline border,
/// a coloured dot for the state.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.icon, required this.label, this.color, this.onTap});
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final w = WanoColors.of(context);
    final c = color ?? w.text2;
    return Padding(
      padding: const EdgeInsets.only(right: 6, top: 6),
      child: Material(
        color: w.surface.withValues(alpha: 0.96),
        elevation: 1,
        shadowColor: Colors.black.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tok.rSmall + 2), side: BorderSide(color: w.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tok.rSmall + 2),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 13, color: c),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12, color: w.text, fontWeight: FontWeight.w500)),
              if (onTap != null) ...[const SizedBox(width: 2), Icon(Icons.chevron_right, size: 14, color: w.muted)],
            ]),
          ),
        ),
      ),
    );
  }
}
