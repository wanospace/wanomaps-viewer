/// WanoMaps brand: the mark (drawn from its geometry, so it is sharp at any size), the wordmark and
/// the short loading screen shown when the app opens. The same geometry makes the launcher icons
/// (`tool/make_brand_assets.py`).
library;

import 'package:flutter/material.dart';

const kBrandGold = Color(0xFFD9A441);
const kBrandDark = Color(0xFF1A1A1A);

/// The mark: a gate over a dome. Design units: x 100..490, y 145..440.
Path wanoMarkPath() {
  final frame = Path()
    ..moveTo(113, 145)
    ..quadraticBezierTo(294, 239, 475, 145)
    ..lineTo(475, 440)
    ..lineTo(113, 440)
    ..close();
  final opening = Path()..addRect(const Rect.fromLTRB(187, 232, 402, 460));
  final clearance = Path()..addOval(Rect.fromCenter(center: const Offset(294, 470), width: 446, height: 328));
  final gate = Path.combine(PathOperation.difference, Path.combine(PathOperation.difference, frame, opening), clearance);

  final dome = Path()..addOval(Rect.fromCenter(center: const Offset(294, 470), width: 402, height: 284));
  final above = Path()
    ..moveTo(100, 435)
    ..quadraticBezierTo(294, 371, 490, 435)
    ..lineTo(490, 300)
    ..lineTo(100, 300)
    ..close();
  return Path.combine(PathOperation.union, gate, Path.combine(PathOperation.intersect, dome, above));
}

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

/// The loading screen over the map when the app opens: the logo for a moment, then it fades out
/// (the map loads underneath meanwhile).
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({super.key, required this.child, this.hold = const Duration(milliseconds: 1400)});
  final Widget child;
  final Duration hold;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay> {
  bool _fading = false, _gone = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.hold, () {
      if (mounted) setState(() => _fading = true);
    });
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        if (!_gone)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: _fading,
              child: AnimatedOpacity(
                opacity: _fading ? 0 : 1,
                duration: const Duration(milliseconds: 450),
                onEnd: () => setState(() => _gone = true),
                child: const ColoredBox(
                  color: kBrandDark,
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      WanoMark(size: 120),
                      SizedBox(height: 22),
                      WanoWordmark(size: 32),
                      SizedBox(height: 28),
                      SizedBox(
                        width: 120,
                        child: LinearProgressIndicator(minHeight: 2, color: kBrandGold, backgroundColor: Color(0x33D9A441)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]);
}
