/// WanoMaps brand: the mark (drawn from its geometry, so it is sharp at any size), the wordmark and
/// the short loading screen shown when the app opens. The same geometry makes the launcher icons
/// (`tool/make_brand_assets.py`).
library;

import 'package:flutter/material.dart';

const kBrandGold = Color(0xFFC6A45A); // Harvest Gold
const kBrandDark = Color(0xFF1A1A1A);

/// The gate (upper part of the mark). Design units: x 100..490, y 145..440.
Path wanoGatePath() {
  final frame = Path()
    ..moveTo(113, 145)
    ..quadraticBezierTo(294, 239, 475, 145)
    ..lineTo(475, 440)
    ..lineTo(113, 440)
    ..close();
  final opening = Path()..addRect(const Rect.fromLTRB(187, 232, 402, 460));
  final clearance = Path()..addOval(Rect.fromCenter(center: const Offset(294, 470), width: 446, height: 328));
  return Path.combine(PathOperation.difference, Path.combine(PathOperation.difference, frame, opening), clearance);
}

/// The dome (lower part of the mark).
Path wanoDomePath() {
  final dome = Path()..addOval(Rect.fromCenter(center: const Offset(294, 470), width: 402, height: 284));
  final above = Path()
    ..moveTo(100, 435)
    ..quadraticBezierTo(294, 371, 490, 435)
    ..lineTo(490, 300)
    ..lineTo(100, 300)
    ..close();
  return Path.combine(PathOperation.intersect, dome, above);
}

/// The mark: a gate over a dome.
Path wanoMarkPath() => Path.combine(PathOperation.union, wanoGatePath(), wanoDomePath());

class WanoMark extends StatelessWidget {
  const WanoMark({super.key, this.size = 48, this.color = kBrandGold});
  final double size; // width
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size * 295 / 390), painter: _MarkPainter(color));
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;
  static final _path = wanoMarkPath();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 390;
    canvas.save();
    canvas.scale(k);
    canvas.translate(-100, -145);
    canvas.drawPath(_path, Paint()..color = color..isAntiAlias = true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

/// "WanoMaps": light "Wano", bold "Maps", as in the logo.
class WanoWordmark extends StatelessWidget {
  const WanoWordmark({super.key, this.size = 28, this.color = kBrandGold});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: 'Wano', style: TextStyle(fontWeight: FontWeight.w300, color: color)),
          TextSpan(text: 'Maps', style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        ]),
        style: TextStyle(fontSize: size, letterSpacing: 0.2, height: 1),
      );
}

/// The opening screen over the map: the gate settles down, the dome rises into it, a thin gold
/// line draws out and the name and tagline appear; then it all fades into the map (which loads
/// underneath meanwhile).
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({super.key, required this.child, this.tagline = ''});
  final Widget child;
  final String tagline;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay> with TickerProviderStateMixin {
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..forward();
  late final _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _intro.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        Future.delayed(const Duration(milliseconds: 450), () => mounted ? _out.forward() : null);
      }
    });
    _out.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(() => _gone = true);
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        if (!_gone)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _out]),
              builder: (_, _) {
                final out = Curves.easeIn.transform(_out.value);
                return IgnorePointer(
                  ignoring: _out.value > 0,
                  child: Opacity(
                    opacity: 1 - out,
                    // Material (not a bare box): gives the text a style, otherwise Flutter marks it
                    // with yellow debug underlines.
                    child: Material(
                      color: kBrandDark,
                      child: _SplashContent(t: _intro.value, out: out, tagline: widget.tagline),
                    ),
                  ),
                );
              },
            ),
          ),
      ]);
}

class _SplashContent extends StatelessWidget {
  const _SplashContent({required this.t, required this.out, required this.tagline});
  final double t, out; // intro 0..1, fade-out 0..1
  final String tagline;

  double _seg(double a, double b, [Curve c = Curves.easeOutCubic]) => c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final gate = _seg(0.0, 0.42);
    final dome = _seg(0.18, 0.55);
    final line = _seg(0.45, 0.75, Curves.easeInOutCubic);
    final name = _seg(0.55, 0.85);
    final tag = _seg(0.72, 1.0);
    return Center(
      child: Transform.scale(
        scale: 1 + 0.03 * out,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 112,
            height: 112 * 295 / 390,
            child: CustomPaint(painter: _AnimatedMarkPainter(gate: gate, dome: dome)),
          ),
          const SizedBox(height: 26),
          Container(width: 132 * line, height: 1.2, color: kBrandGold.withValues(alpha: 0.8)),
          const SizedBox(height: 20),
          Opacity(
            opacity: name,
            child: Transform.translate(
              offset: Offset(0, 6 * (1 - name)),
              child: Text.rich(
                TextSpan(children: const [
                  TextSpan(text: 'Wano', style: TextStyle(fontWeight: FontWeight.w300)),
                  TextSpan(text: 'Maps', style: TextStyle(fontWeight: FontWeight.w700)),
                ]),
                style: TextStyle(fontSize: 30, color: kBrandGold, height: 1, letterSpacing: 0.6 + 3 * (1 - name)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Opacity(
            opacity: tag * 0.75,
            child: Text(
              tagline.toUpperCase(),
              style: TextStyle(fontSize: 10.5, color: const Color(0xFFE8DCC2), letterSpacing: 2.6 + 1.5 * (1 - tag), fontWeight: FontWeight.w400),
            ),
          ),
        ]),
      ),
    );
  }
}

class _AnimatedMarkPainter extends CustomPainter {
  _AnimatedMarkPainter({required this.gate, required this.dome});
  final double gate, dome;
  static final _gate = wanoGatePath(), _dome = wanoDomePath();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 390;
    canvas.save();
    canvas.scale(k);
    canvas.translate(-100, -145);
    // gate settles down from above
    canvas.save();
    canvas.translate(0, -36 * (1 - gate));
    canvas.drawPath(_gate, Paint()..color = kBrandGold.withValues(alpha: gate));
    canvas.restore();
    // dome rises into the gate, revealed from its base
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(90, 440 - 120 * dome - 10, 500, 450));
    canvas.translate(0, 30 * (1 - dome));
    canvas.drawPath(_dome, Paint()..color = kBrandGold.withValues(alpha: dome));
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AnimatedMarkPainter old) => old.gate != gate || old.dome != dome;
}
