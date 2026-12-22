import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The small drawn scene on each service tile, the website's ServiceScene:
/// steam rising from a bowl (Food), a basket of produce settling (Groceries),
/// a taxi on a moving road (Taxi). Drawn in code, nothing to download. It
/// stands still when the phone asks for less motion.
///
/// The drawing uses the website's SVG coordinates (x 80–170, y 20–100) and
/// sits in the tile's bottom-right corner over a ground band (a table, a
/// counter, a road) that spans the tile.
class ServiceScene extends StatefulWidget {
  const ServiceScene({super.key, required this.code, required this.selected});
  final String code;
  final bool selected;

  /// The tile's background for [code] (light or dark theme), when not selected.
  static Color tint(String code, Brightness b) {
    final dark = b == Brightness.dark;
    return switch (code) {
      'grocery' => dark ? const Color(0xFF23301C) : const Color(0xFFE6F1DC),
      'taxi' => dark ? const Color(0xFF3A3216) : const Color(0xFFFDF3C7),
      'marketplace' => dark ? const Color(0xFF2C2236) : const Color(0xFFEFE6F6),
      _ => dark ? const Color(0xFF3A2617) : const Color(0xFFFDEBD3),
    };
  }

  @override
  State<ServiceScene> createState() => _ServiceSceneState();
}

class _ServiceSceneState extends State<ServiceScene> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 8100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _clock.stop();
      _clock.value = 0.3;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, _) => CustomPaint(
              painter: _ScenePainter(
                code: widget.code,
                selected: widget.selected,
                dark: Theme.of(context).brightness == Brightness.dark,
                // Seconds into the loop (0–8.1 s).
                t: _clock.value * 8.1,
                still: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
              ),
            ),
          ),
        ),
      );
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({required this.code, required this.selected, required this.dark, required this.t, required this.still});
  final String code;
  final bool selected;
  final bool dark;
  final double t;
  final bool still;

  static const _brown = Color(0xFFB5652B);
  static const _brownDark = Color(0xFF8A4A1F);
  static const _green = Color(0xFF3F8F3A);
  static const _greenDark = Color(0xFF2F7A2B);
  static const _red = Color(0xFFE0452B);
  static const _orange = Color(0xFFF28C18);
  static const _yellow = Color(0xFFF2B33D);

  Paint _fill(Color c) => Paint()..color = c;
  Paint _line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    _ground(canvas, size);
    // The drawing: 90 × 80 units, 70% of the tile's height, bottom-right.
    final h = size.height * 0.72;
    final scale = h / 80;
    canvas.save();
    canvas.translate(size.width - 90 * scale, size.height * 0.98 - h);
    canvas.scale(scale);
    canvas.translate(-80, -20);
    switch (code) {
      case 'grocery':
        _grocery(canvas);
      case 'taxi':
        _taxi(canvas);
      case 'marketplace':
        _marketplace(canvas);
      default:
        _food(canvas);
    }
    canvas.restore();
  }

  void _ground(Canvas canvas, Size size) {
    final band = Rect.fromLTWH(0, size.height * 0.84, size.width, size.height * 0.16);
    if (code == 'taxi') {
      canvas.drawRect(band, _fill(const Color(0xFF3A3A3F)));
      // The road goes by: dashes move left 36 px every 0.8 s.
      final shift = still ? 0.0 : (t / 0.8 % 1) * 36;
      final y = band.center.dy;
      for (var x = -shift; x < size.width; x += 36) {
        canvas.drawLine(Offset(x, y), Offset(x + 18, y), Paint()
          ..color = const Color(0xFFFFF4C2)
          ..strokeWidth = 2);
      }
      return;
    }
    final color = switch (code) {
      'grocery' => dark ? const Color(0xFF2F3F25) : const Color(0xFFCFE0BD),
      'marketplace' => dark ? const Color(0xFF3A2D48) : const Color(0xFFDCCBE9),
      _ => dark ? const Color(0xFF4D3320) : const Color(0xFFECC9A0),
    };
    canvas.drawRect(band, _fill(selected ? color.withValues(alpha: 0.3) : color));
  }

  void _shadow(Canvas canvas, double rx, double opacity) =>
      canvas.drawOval(Rect.fromCenter(center: const Offset(120, 90.5), width: rx * 2, height: 8), _fill(Colors.black.withValues(alpha: opacity)));

  void _food(Canvas canvas) {
    // Three wisps of steam, each rising and fading over 2.7 s, 0.9 s apart.
    final steam = selected ? Colors.white : _brown;
    for (var i = 0; i < 3; i++) {
      final p = still ? 0.5 : ((t - i * 0.9) / 2.7) % 1;
      final opacity = still ? 0.45 : (p < 0.35 ? p / 0.35 : (1 - p) / 0.65) * 0.55;
      final dy = still ? 0.0 : 6 - 16 * p;
      final x = 108.0 + i * 12;
      final path = Path()
        ..moveTo(x, 56 + dy)
        ..quadraticBezierTo(x - 5, 50 + dy, x, 44 + dy)
        ..quadraticBezierTo(x + 5, 38 + dy, x, 32 + dy);
      canvas.drawPath(path, _line(steam.withValues(alpha: opacity.clamp(0, 1)), 2.6));
    }
    _shadow(canvas, 34, 0.08);
    final bowl = Path()
      ..moveTo(90, 64)
      ..lineTo(150, 64)
      ..arcToPoint(const Offset(90, 64), radius: const Radius.elliptical(30, 24))
      ..close();
    canvas.drawPath(bowl, _fill(_brown));
    canvas.drawLine(const Offset(96, 74), const Offset(144, 74), _line(_brownDark.withValues(alpha: 0.5), 2));
    canvas.drawOval(Rect.fromCenter(center: const Offset(120, 64), width: 60, height: 10), _fill(_brownDark));
    canvas.drawOval(Rect.fromCenter(center: const Offset(120, 62), width: 50, height: 11), _fill(const Color(0xFFFFF7EA)));
    canvas.drawCircle(const Offset(109, 59.5), 4, _fill(_green));
    canvas.drawCircle(const Offset(120, 58), 4.2, _fill(_red));
    canvas.drawCircle(const Offset(130, 60), 3.4, _fill(_yellow));
    final sticks = _line(const Color(0xFF6B3A17), 2.4);
    canvas.drawLine(const Offset(138, 40), const Offset(150, 62), sticks);
    canvas.drawLine(const Offset(143, 38), const Offset(154, 61), sticks);
  }

  void _grocery(Canvas canvas) {
    _shadow(canvas, 34, 0.08);
    final handle = Path()
      ..moveTo(96, 60)
      ..quadraticBezierTo(120, 18, 144, 60);
    canvas.drawPath(handle, _line(_brownDark, 4));
    // The produce settles: up 2.5 units and back every 2.8 s.
    final bob = still ? 0.0 : -2.5 * (0.5 - 0.5 * math.cos(2 * math.pi * (t / 2.8)));
    canvas.save();
    canvas.translate(0, bob);
    final leaf = Path()
      ..moveTo(140, 60)
      ..cubicTo(142, 46, 150, 40, 152, 34)
      ..cubicTo(150, 42, 146, 52, 142, 60)
      ..close();
    canvas.drawPath(leaf, _fill(_greenDark));
    canvas.save();
    canvas.translate(139, 50);
    canvas.rotate(18 * math.pi / 180);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 12, height: 26), _fill(_green));
    canvas.restore();
    canvas.drawCircle(const Offset(106, 54), 9, _fill(_red));
    canvas.drawPath(
      Path()
        ..moveTo(106, 45)
        ..quadraticBezierTo(109, 40, 113, 41),
      _line(_greenDark, 2),
    );
    canvas.drawCircle(const Offset(123, 52), 9.5, _fill(_orange));
    canvas.drawCircle(const Offset(120, 49), 2, _fill(Colors.white.withValues(alpha: 0.5)));
    canvas.restore();
    final basket = Path()
      ..moveTo(88, 58)
      ..lineTo(152, 58)
      ..lineTo(145, 89)
      ..lineTo(95, 89)
      ..close();
    canvas.drawPath(basket, _fill(_brown));
    final weave = _line(_brownDark.withValues(alpha: 0.6), 1.6);
    for (final (y, inset) in [(66.0, 2.0), (74.0, 4.0), (82.0, 6.0)]) {
      canvas.drawLine(Offset(88 + inset, y), Offset(152 - inset, y), weave);
    }
    canvas.drawLine(const Offset(104, 58), const Offset(107, 89), weave);
    canvas.drawLine(const Offset(120, 58), const Offset(120, 89), weave);
    canvas.drawLine(const Offset(136, 58), const Offset(133, 89), weave);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(86, 55, 68, 6), const Radius.circular(3)), _fill(_brownDark));
  }

  void _marketplace(Canvas canvas) {
    // A shopping bag with a tick, and a price tag that bobs (the grocery basket's rhythm).
    canvas.drawOval(Rect.fromCenter(center: const Offset(120, 91), width: 64, height: 8), _fill(Colors.black.withValues(alpha: 0.08)));
    final handle = Path()
      ..moveTo(108, 56)
      ..quadraticBezierTo(108, 40, 120, 40)
      ..quadraticBezierTo(132, 40, 132, 56);
    canvas.drawPath(handle, _line(const Color(0xFF6B3A17), 3.4));
    final bag = Path()
      ..moveTo(94, 56)
      ..lineTo(146, 56)
      ..lineTo(142, 90)
      ..lineTo(98, 90)
      ..close();
    canvas.drawPath(bag, _fill(_brown));
    canvas.drawLine(const Offset(94, 56), const Offset(146, 56), Paint()
      ..color = _brownDark
      ..strokeWidth = 3);
    canvas.drawCircle(const Offset(120, 72), 7, _fill(const Color(0xFFFFF7EA)));
    final tick = Path()
      ..moveTo(116.5, 72)
      ..lineTo(119, 74.5)
      ..lineTo(123.5, 69.5);
    canvas.drawPath(tick, _line(_brown, 2));
    final bob = still ? 0.0 : -2.5 * (0.5 - 0.5 * math.cos(2 * math.pi * (t / 2.8)));
    canvas.save();
    canvas.translate(0, bob);
    final tag = Path()
      ..moveTo(146, 60)
      ..lineTo(158, 54)
      ..lineTo(164, 66)
      ..lineTo(152, 72)
      ..close();
    canvas.drawPath(tag, _fill(_yellow));
    canvas.drawCircle(const Offset(151, 62), 1.8, _fill(_brownDark));
    final string = Path()
      ..moveTo(146, 60)
      ..quadraticBezierTo(142, 58, 140, 61);
    canvas.drawPath(string, _line(_brownDark, 1.4));
    canvas.restore();
  }

  void _taxi(Canvas canvas) {
    // The engine hums: a small bounce every 0.45 s.
    final bump = still ? 0.0 : -0.8 * (0.5 - 0.5 * math.cos(2 * math.pi * (t / 0.45)));
    canvas.save();
    canvas.translate(0, bump);
    canvas.drawOval(Rect.fromCenter(center: const Offset(120, 91), width: 72, height: 7), _fill(Colors.black.withValues(alpha: 0.18)));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(114, 46, 13, 6), const Radius.circular(1.5)), _fill(const Color(0xFF2B1206)));
    final body = Path()
      ..moveTo(86, 74)
      ..quadraticBezierTo(86, 64, 95, 64)
      ..lineTo(103, 64)
      ..lineTo(114, 52)
      ..lineTo(136, 52)
      ..quadraticBezierTo(140, 52, 143, 55)
      ..lineTo(152, 64)
      ..lineTo(158, 64)
      ..quadraticBezierTo(167, 64, 167, 74)
      ..lineTo(167, 82)
      ..lineTo(86, 82)
      ..close();
    canvas.drawPath(body, _fill(_yellow));
    final window = Path()
      ..moveTo(116, 55)
      ..lineTo(135, 55)
      ..quadraticBezierTo(137, 55, 139, 57)
      ..lineTo(146, 64)
      ..lineTo(112, 64)
      ..close();
    canvas.drawPath(window, _fill(const Color(0xFFCFE6F5)));
    canvas.drawLine(const Offset(126, 55), const Offset(126, 64), Paint()
      ..color = _yellow
      ..strokeWidth = 2.5);
    canvas.drawLine(const Offset(86, 74), const Offset(167, 74), Paint()
      ..color = const Color(0xFFD99A22)
      ..strokeWidth = 2);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(158, 68, 6, 4), const Radius.circular(1.5)), _fill(const Color(0xFFFFF4C2)));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(86, 69, 5, 4), const Radius.circular(1.5)), _fill(_red));
    for (final x in [102.0, 148.0]) {
      canvas.drawCircle(Offset(x, 82), 8, _fill(const Color(0xFF1F1F22)));
      canvas.drawCircle(Offset(x, 82), 3.2, _fill(const Color(0xFFB8B8BD)));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.t != t || old.selected != selected || old.dark != dark || old.code != code || old.still != still;
}
