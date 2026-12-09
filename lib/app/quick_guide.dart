import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'help_legal.dart' show kQuickGuide;
import 'i18n.dart';

/// Quick guide as a swipeable tutorial: each step has a small looping motion illustration of the
/// app, drawn in code (no video files, works offline, follows light/dark theme).
class QuickGuidePage extends StatefulWidget {
  const QuickGuidePage({super.key});

  @override
  State<QuickGuidePage> createState() => _QuickGuidePageState();
}

class _QuickGuidePageState extends State<QuickGuidePage> {
  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) => _pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = _index == kQuickGuide.length - 1;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Quick guide'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: kQuickGuide.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => _Step(index: i, active: i == _index),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < kQuickGuide.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(color: i == _index ? scheme.primary : scheme.outlineVariant, borderRadius: BorderRadius.circular(4)),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  TextButton(onPressed: _index == 0 ? null : () => _go(_index - 1), child: Text(tr('Back'))),
                  const Spacer(),
                  FilledButton(onPressed: last ? () => Navigator.pop(context) : () => _go(_index + 1), child: Text(last ? tr('Done') : tr('Next'))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatefulWidget {
  const _Step({required this.index, required this.active});
  final int index;
  final bool active;

  @override
  State<_Step> createState() => _StepState();
}

class _StepState extends State<_Step> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Step old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// Only the visible step moves; with "remove animations" on, a still frame is shown.
  void _sync() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _anim.value = 0.8;
    } else if (widget.active && !_anim.isAnimating) {
      _anim.repeat();
    } else if (!widget.active) {
      _anim.stop();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (title, body) = kQuickGuide[widget.index];
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Column(
          children: [
            SizedBox(
              height: math.min(box.maxHeight * 0.58, 420),
              child: AspectRatio(
                aspectRatio: 0.56,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F2A24),
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: [BoxShadow(color: scheme.shadow.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 8))],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(7),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: AnimatedBuilder(
                        animation: _anim,
                        builder: (_, _) => CustomPaint(size: Size.infinite, painter: _ScenePainter(widget.index, _anim.value, scheme)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(trf('Step {n} of {all}', {'n': widget.index + 1, 'all': kQuickGuide.length}), style: t.labelMedium?.copyWith(color: scheme.primary)),
            const SizedBox(height: 4),
            Text(tr(title), style: t.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(tr(body), style: t.bodyMedium, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Draws step [step] of the guide at loop time [t] (0–1).
class _ScenePainter extends CustomPainter {
  _ScenePainter(this.step, this.t, this.cs);
  final int step;
  final double t;
  final ColorScheme cs;

  static const _blue = Color(0xFF1E6FD9), _red = Color(0xFFD81B60);

  @override
  void paint(Canvas c, Size s) {
    [_open, _position, _mark, _measure, _track, _route, _weather, _print][step.clamp(0, 7)](c, s);
  }

  double _ease(double x) => Curves.easeInOutCubic.transform(x.clamp(0.0, 1.0));
  double _seg(double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
  Offset _p(Size s, double x, double y) => Offset(s.width * x, s.height * y);

  void _map(Canvas c, Rect r) {
    c.save();
    c.clipRect(r);
    c.drawRect(r, Paint()..color = const Color(0xFFEEF0E6));
    Offset q(double x, double y) => Offset(r.left + r.width * x, r.top + r.height * y);
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromPoints(q(0.08, 0.58), q(0.45, 0.82)), const Radius.circular(10)),
      Paint()..color = const Color(0xFFCFE3C1),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromPoints(q(0.62, 0.12), q(0.92, 0.3)), const Radius.circular(8)),
      Paint()..color = const Color(0xFFDCE6CF),
    );
    final river = Path()
      ..moveTo(q(-0.1, 0.92).dx, q(-0.1, 0.92).dy)
      ..quadraticBezierTo(q(0.5, 0.7).dx, q(0.5, 0.7).dy, q(1.1, 0.88).dx, q(1.1, 0.88).dy);
    c.drawPath(
      river,
      Paint()
        ..color = const Color(0xFFB7D5EA)
        ..style = PaintingStyle.stroke
        ..strokeWidth = r.width * 0.05,
    );
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = r.width * 0.035
      ..strokeCap = StrokeCap.round;
    c.drawLine(q(-0.1, 0.36), q(1.1, 0.4), road);
    c.drawLine(q(0.58, -0.1), q(0.52, 1.1), road);
    c.drawLine(q(0.1, 0.1), q(0.5, 0.38), road..strokeWidth = r.width * 0.022);
    c.restore();
  }

  void _text(Canvas c, String text, Offset at, {double size = 11, Color? color, FontWeight weight = FontWeight.w600, bool center = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: size, color: color ?? cs.onSurface, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, center ? at - Offset(tp.width / 2, tp.height / 2) : at);
  }

  void _chip(Canvas c, Rect r, String text, {Color? bg, Color? fg}) {
    c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)), Paint()..color = bg ?? cs.surface);
    _text(c, text, r.center, size: r.height * 0.42, color: fg, center: true);
  }

  void _finger(Canvas c, Offset at, double press) {
    c.drawCircle(at, 14 + 8 * press, Paint()..color = Colors.black.withValues(alpha: 0.12 * (1 - press)));
    c.drawCircle(at, 11, Paint()..color = Colors.white.withValues(alpha: 0.9));
    c.drawCircle(
      at,
      11,
      Paint()
        ..color = Colors.black26
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _gpsDot(Canvas c, Offset at, {double heading = 0}) {
    final cone = Path()
      ..moveTo(at.dx, at.dy)
      ..arcTo(Rect.fromCircle(center: at, radius: 30), heading - math.pi / 2 - 0.45, 0.9, false)
      ..close();
    c.drawPath(cone, Paint()..color = _blue.withValues(alpha: 0.18));
    c.drawCircle(at, 9, Paint()..color = Colors.white);
    c.drawCircle(at, 6.5, Paint()..color = _blue);
  }

  void _pin(Canvas c, Offset tip, Color color, double scale) {
    final r = 10 * scale;
    final head = tip - Offset(0, r * 2.2);
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(head.dx - r * 1.3, head.dy + r * 0.6, head.dx - r, head.dy)
      ..arcToPoint(Offset(head.dx + r, head.dy), radius: Radius.circular(r))
      ..quadraticBezierTo(head.dx + r * 1.3, head.dy + r * 0.6, tip.dx, tip.dy);
    c.drawPath(path, Paint()..color = color);
    c.drawCircle(head, r * 0.4, Paint()..color = Colors.white);
  }

  // 1. Home: tap a map card, it opens full screen.
  void _open(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = cs.surfaceContainerLow);
    _text(c, 'WanoMaps', _p(s, 0.08, 0.06), size: 15, weight: FontWeight.w800);
    final cards = [for (var i = 0; i < 3; i++) Rect.fromLTWH(s.width * 0.08, s.height * (0.16 + i * 0.26), s.width * 0.84, s.height * 0.22)];
    for (final (i, r) in cards.indexed) {
      c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(14)), Paint()..color = cs.surface);
      _map(c, Rect.fromLTWH(r.left + 8, r.top + 8, r.width * 0.38, r.height - 16));
      _text(c, ['Estate map', 'Survey 2026', 'Rivers'][i], Offset(r.left + r.width * 0.46, r.top + 14), size: 11);
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(r.left + r.width * 0.46, r.top + 34, r.width * 0.4, 6), const Radius.circular(3)),
        Paint()..color = cs.outlineVariant,
      );
    }
    final tap = _seg(0.15, 0.35), open = _ease(_seg(0.35, 0.65));
    if (t < 0.4) _finger(c, cards[0].center, tap);
    if (open > 0) {
      final r = Rect.lerp(cards[0], Offset.zero & s, open)!;
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(14 * (1 - open))));
      _map(c, r);
      c.restore();
    }
  }

  // 2. My location: the dot pulses and the map follows.
  void _position(Canvas c, Size s) {
    final shift = 30 * (1 - _ease(_seg(0.1, 0.45)));
    _map(c, (Offset(0, shift) & s).inflate(40));
    final at = _p(s, 0.5, 0.5);
    final pulse = (t * 2) % 1;
    c.drawCircle(at, 10 + 34 * pulse, Paint()..color = _blue.withValues(alpha: 0.25 * (1 - pulse)));
    c.drawCircle(at, 26, Paint()..color = _blue.withValues(alpha: 0.10));
    _gpsDot(c, at, heading: math.sin(t * 2 * math.pi) * 0.6);
    final btn = _p(s, 0.84, 0.78);
    c.drawCircle(btn, 18, Paint()..color = cs.surface);
    c.drawCircle(
      btn,
      7,
      Paint()
        ..color = _blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    if (t < 0.2) _finger(c, btn, _seg(0, 0.15));
    _chip(c, Rect.fromCenter(center: _p(s, 0.5, 0.08), width: s.width * 0.42, height: 22), 'GPS ±4 m');
  }

  // 3. Mark: a pin drops on the crosshair, its name appears.
  void _mark(Canvas c, Size s) {
    _map(c, Offset.zero & s);
    final at = _p(s, 0.5, 0.48);
    final cross = Paint()
      ..color = Colors.black87
      ..strokeWidth = 2;
    c.drawLine(at - const Offset(16, 0), at + const Offset(16, 0), cross);
    c.drawLine(at - const Offset(0, 16), at + const Offset(0, 16), cross);
    final drop = _seg(0.15, 0.5);
    final y = Curves.bounceOut.transform(drop);
    if (drop > 0) _pin(c, at - Offset(0, 80 * (1 - y)), _red, 1.2);
    if (t > 0.55) {
      _chip(c, Rect.fromCenter(center: at + const Offset(0, 22), width: 74, height: 20), 'Survey point', bg: cs.surface);
    }
    final btn = Rect.fromCenter(center: _p(s, 0.5, 0.92), width: s.width * 0.5, height: 30);
    _chip(c, btn, 'Mark', bg: cs.primary, fg: cs.onPrimary);
    if (t < 0.18) _finger(c, btn.center, _seg(0, 0.14));
  }

  // 4. Measure: corners are added one by one, the area appears.
  void _measure(Canvas c, Size s) {
    _map(c, Offset.zero & s);
    final pts = [_p(s, 0.22, 0.3), _p(s, 0.74, 0.24), _p(s, 0.8, 0.64), _p(s, 0.28, 0.7)];
    final n = (t * 6).floor().clamp(0, 4);
    final line = Paint()
      ..color = _blue
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    if (n == 4) {
      c.drawPath(Path()..addPolygon(pts, true), Paint()..color = _blue.withValues(alpha: 0.18));
      c.drawPath(Path()..addPolygon(pts, true), line);
      _chip(c, Rect.fromCenter(center: _p(s, 0.51, 0.47), width: 92, height: 24), '2.4 ha · 640 m');
    } else {
      for (var i = 1; i < n; i++) {
        c.drawLine(pts[i - 1], pts[i], line);
      }
    }
    for (var i = 0; i < n; i++) {
      c.drawCircle(pts[i], 6, Paint()..color = Colors.white);
      c.drawCircle(pts[i], 4, Paint()..color = _blue);
    }
    if (n < 4) {
      final next = pts[n];
      c.drawCircle(
        next,
        12,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    _chip(
      c,
      Rect.fromCenter(center: _p(s, 0.5, 0.92), width: s.width * 0.4, height: 30),
      '+ Add',
      bg: cs.primary,
      fg: cs.onPrimary,
    );
  }

  // 5. Track: the line grows behind you, REC blinks.
  void _track(Canvas c, Size s) {
    _map(c, Offset.zero & s);
    final path = Path()
      ..moveTo(s.width * 0.15, s.height * 0.85)
      ..cubicTo(s.width * 0.3, s.height * 0.5, s.width * 0.75, s.height * 0.75, s.width * 0.62, s.height * 0.42)
      ..cubicTo(s.width * 0.5, s.height * 0.15, s.width * 0.85, s.height * 0.2, s.width * 0.86, s.height * 0.12);
    final metric = path.computeMetrics().first;
    final k = _ease(_seg(0.05, 0.9));
    c.drawPath(
      metric.extractPath(0, metric.length * k),
      Paint()
        ..color = _red
        ..strokeWidth = 4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    final tan = metric.getTangentForOffset(metric.length * k);
    if (tan != null) _gpsDot(c, tan.position, heading: math.pi / 2 - tan.angle);
    final rec = Rect.fromLTWH(s.width * 0.06, s.height * 0.05, s.width * 0.42, 24);
    c.drawRRect(RRect.fromRectAndRadius(rec, const Radius.circular(12)), Paint()..color = cs.surface);
    if ((t * 4).floor().isEven) c.drawCircle(Offset(rec.left + 14, rec.center.dy), 5, Paint()..color = _red);
    _text(c, 'REC · ${(1.8 * k).toStringAsFixed(1)} km', Offset(rec.left + 25, rec.top + 5), size: 10.5);
    _chip(c, Rect.fromCenter(center: _p(s, 0.5, 0.93), width: s.width * 0.8, height: 24), tr('Screen locked: still recording'));
  }

  // 6. Route: the arrow follows the line, distance counts down, turns are spoken.
  void _route(Canvas c, Size s) {
    _map(c, Offset.zero & s);
    final path = Path()
      ..moveTo(s.width * 0.3, s.height * 0.72)
      ..lineTo(s.width * 0.55, s.height * 0.38)
      ..lineTo(s.width * 0.82, s.height * 0.4)
      ..lineTo(s.width * 0.8, s.height * 0.12);
    final metric = path.computeMetrics().first;
    c.drawPath(
      path,
      Paint()
        ..color = _blue
        ..strokeWidth = 5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    _pin(c, Offset(s.width * 0.8, s.height * 0.12), _red, 0.9);
    final k = _ease(_seg(0.0, 0.92));
    final tan = metric.getTangentForOffset(metric.length * k);
    if (tan != null) _gpsDot(c, tan.position, heading: math.pi / 2 - tan.angle);
    // bottom panel
    final panel = Rect.fromLTWH(s.width * 0.05, s.height * 0.76, s.width * 0.9, s.height * 0.2);
    c.drawRRect(RRect.fromRectAndRadius(panel, const Radius.circular(12)), Paint()..color = cs.surface);
    final left = (600 * (1 - k) / 10).round() * 10;
    _text(
      c,
      left <= 20 ? tr('You have arrived') : '$left m · ${(left / 70).ceil()} min',
      Offset(panel.left + 12, panel.top + 10),
      size: 15,
      weight: FontWeight.w800,
    );
    _text(
      c,
      left > 420 ? trf('Next: {turn} in {m}', {'turn': tr('turn right'), 'm': '${left - 420} m'}) : trf('Arrive about {t}', {'t': '17:05'}),
      Offset(panel.left + 12, panel.top + 34),
      size: 10,
      weight: FontWeight.w500,
    );
    // speaker waves while a turn is spoken
    final speaking = (t > 0.2 && t < 0.4) || t > 0.88;
    final sp = Offset(panel.right - 24, panel.top + 20);
    c.drawCircle(sp, 4, Paint()..color = cs.primary);
    if (speaking) {
      for (var i = 1; i <= 2; i++) {
        c.drawArc(
          Rect.fromCircle(center: sp, radius: 5.0 + 5 * i),
          -0.8,
          1.6,
          false,
          Paint()
            ..color = cs.primary.withValues(alpha: 0.9 - 0.3 * i)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
  }

  // 7. Weather: rain radar drifts over the map.
  void _weather(Canvas c, Size s) {
    _map(c, Offset.zero & s);
    final dx = s.width * (t * 0.6 - 0.2);
    for (final (x, y, r) in [(0.25, 0.3, 0.22), (0.6, 0.55, 0.28), (0.15, 0.7, 0.16)]) {
      final center = Offset(s.width * x + dx, s.height * y);
      final rad = s.width * r;
      c.drawCircle(
        center,
        rad,
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0xCCF2C200), const Color(0xAA3FB950), const Color(0x003FB950)],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: rad)),
      );
    }
    _chip(c, Rect.fromCenter(center: _p(s, 0.5, 0.08), width: s.width * 0.5, height: 22), 'Rain radar · now');
    final card = Rect.fromLTWH(s.width * 0.08, s.height * 0.8, s.width * 0.84, s.height * 0.14);
    c.drawRRect(RRect.fromRectAndRadius(card, const Radius.circular(12)), Paint()..color = cs.surface);
    _text(c, '29°C · rain 70%', Offset(card.left + 12, card.top + 8), size: 14, weight: FontWeight.w800);
  }

  // 8. Print: the map becomes a PDF page with legend and north arrow.
  void _print(Canvas c, Size s) {
    final k = _ease(_seg(0.1, 0.5));
    c.drawRect(Offset.zero & s, Paint()..color = Color.lerp(const Color(0xFFEEF0E6), cs.surfaceContainerHigh, k)!);
    final page = Rect.fromCenter(center: _p(s, 0.5, 0.46), width: s.width * 0.72, height: s.height * 0.62);
    final r = Rect.lerp(Offset.zero & s, page, k)!;
    c.drawRect(r, Paint()..color = Colors.white);
    final mapRect = Rect.fromLTRB(r.left + 10 * k, r.top + 10 * k, r.right - 10 * k, r.bottom - r.height * 0.22 * k);
    _map(c, mapRect);
    if (k > 0.95) {
      c.drawRect(
        mapRect,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke,
      );
      _text(c, 'N ▲', Offset(mapRect.right - 26, mapRect.top + 4), size: 9, color: Colors.black87);
      for (var i = 0; i < 3; i++) {
        c.drawRect(Rect.fromLTWH(r.left + 12, mapRect.bottom + 8 + i * 10, 10, 6), Paint()..color = [_red, _blue, const Color(0xFF6BAF5B)][i]);
        c.drawRect(Rect.fromLTWH(r.left + 26, mapRect.bottom + 9 + i * 10, 40, 4), Paint()..color = Colors.black26);
      }
    }
    final badge = _seg(0.6, 0.75);
    if (badge > 0) {
      final b = Rect.fromCenter(center: Offset(page.right - 6, page.top + 6), width: 46 * badge, height: 24 * badge);
      _chip(c, b, 'PDF', bg: _red, fg: Colors.white);
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.t != t || old.step != step || old.cs != cs;
}
