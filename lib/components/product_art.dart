import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shoe_app/models/product.dart';

/// Flat product illustration tinted with the listing's colour. Decorative:
/// the product name is always next to it.
class ProductArtView extends StatelessWidget {
  const ProductArtView({super.key, required this.art, required this.color});

  final ProductArt art;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(painter: _ArtPainter(art, color)),
        ),
      );
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.art, this.color);

  final ProductArt art;
  final Color color;

  Color get dark => Color.lerp(color, Colors.black, 0.28)!;
  Color get light => Color.lerp(color, Colors.white, 0.4)!;
  static const green = Color(0xFF3E8E41);
  static const cream = Color(0xFFFFFBF0);

  Paint fill(Color c) => Paint()..color = c;
  Paint stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = w;

  RRect box(double l, double t, double r, double b, double radius) =>
      RRect.fromLTRBR(l, t, r, b, Radius.circular(radius));

  void leaf(Canvas c, Offset from, double angle, double length, Color col) {
    c.save();
    c.translate(from.dx, from.dy);
    c.rotate(angle);
    final w = length * 0.34;
    c.drawPath(
        Path()
          ..quadraticBezierTo(w, -length * 0.5, 0, -length)
          ..quadraticBezierTo(-w, -length * 0.5, 0, 0),
        fill(col));
    c.restore();
  }

  /// Paper label with a small leaf mark, shared by all the packaging.
  void label(Canvas c, double l, double t, double r, double b) {
    c.drawRRect(box(l, t, r, b, 2), fill(cream));
    final x = (l + r) / 2;
    final h = b - t;
    leaf(c, Offset(x, t + h * 0.62), 0.5, h * 0.44, green);
    leaf(c, Offset(x, t + h * 0.62), -0.5, h * 0.44, green);
    c.drawLine(Offset(x - (r - l) * 0.28, t + h * 0.8),
        Offset(x + (r - l) * 0.28, t + h * 0.8), stroke(dark, 2));
  }

  /// Soft shading down the right-hand side of [shape].
  void shade(Canvas c, Path shape, double fromX) {
    c.save();
    c.clipPath(shape);
    c.drawRect(
        Rect.fromLTRB(fromX, 0, 100, 100), fill(Colors.black.withAlpha(26)));
    c.restore();
  }

  void solid(Canvas c, Path shape, double shadeFrom) {
    c.drawPath(shape, fill(color));
    shade(c, shape, shadeFrom);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    canvas.drawOval(
        const Rect.fromLTRB(20, 86, 80, 94), fill(Colors.black.withAlpha(20)));
    switch (art) {
      case ProductArt.apple:
        final body = Path()
          ..moveTo(50, 36)
          ..cubicTo(66, 24, 86, 34, 84, 56)
          ..cubicTo(82, 78, 66, 94, 50, 87)
          ..cubicTo(34, 94, 18, 78, 16, 56)
          ..cubicTo(14, 34, 34, 24, 50, 36);
        solid(canvas, body, 68);
        canvas.drawLine(
            const Offset(50, 38), const Offset(53, 20), stroke(dark, 3.5));
        leaf(canvas, const Offset(53, 27), 1.1, 24, green);
        canvas.drawArc(const Rect.fromLTRB(24, 42, 46, 74), math.pi, 1, false,
            stroke(light, 4));
      case ProductArt.avocado:
        Path pear(double inset) => Path()
          ..moveTo(50, 12 + inset)
          ..cubicTo(64 - inset * .5, 12 + inset, 64 - inset * .5, 32,
              74 - inset * .7, 48)
          ..cubicTo(88 - inset, 72, 72 - inset * .4, 90 - inset, 50, 90 - inset)
          ..cubicTo(
              28 + inset * .4, 90 - inset, 12 + inset, 72, 26 + inset * .7, 48)
          ..cubicTo(
              36 + inset * .5, 32, 36 + inset * .5, 12 + inset, 50, 12 + inset);
        canvas.drawPath(pear(0), fill(dark));
        canvas.drawPath(pear(4), fill(const Color(0xFFB9D66B)));
        canvas.drawPath(pear(9), fill(const Color(0xFFEDF3B0)));
        canvas.drawCircle(
            const Offset(50, 64), 14, fill(const Color(0xFF7A4A26)));
        canvas.drawCircle(
            const Offset(45, 59), 4, fill(const Color(0xFFA8703F)));
      case ProductArt.greens:
        for (final (angle, length, c) in [
          (-0.75, 58.0, dark),
          (0.75, 58.0, dark),
          (-0.4, 70.0, color),
          (0.4, 70.0, color),
          (0.0, 76.0, light),
        ]) {
          leaf(canvas, const Offset(50, 86), angle, length, c);
          canvas.drawLine(
              const Offset(50, 86),
              Offset(50 + math.sin(angle) * length * .8,
                  86 - math.cos(angle) * length * .8),
              stroke(Colors.white.withAlpha(120), 1.4));
        }
        canvas.drawRRect(box(41, 72, 59, 80, 3), fill(const Color(0xFFD9A441)));
      case ProductArt.carrot:
        for (final (x, tilt) in [(34.0, 0.16), (66.0, -0.16), (50.0, 0.0)]) {
          canvas.save();
          canvas.translate(x, 36);
          canvas.rotate(tilt);
          for (final a in [-0.45, 0.0, 0.45]) {
            leaf(canvas, Offset.zero, a, 27, green);
          }
          final root = Path()
            ..moveTo(-11, 3)
            ..quadraticBezierTo(0, -6, 11, 3)
            ..quadraticBezierTo(9, 32, 0, 54)
            ..quadraticBezierTo(-9, 32, -11, 3);
          canvas.drawPath(root, fill(x == 50 ? color : dark));
          canvas.drawLine(
              const Offset(-8, 12), const Offset(-1, 13), stroke(light, 1.8));
          canvas.drawLine(
              const Offset(2, 24), const Offset(7, 23), stroke(light, 1.8));
          canvas.restore();
        }
      case ProductArt.berries:
        leaf(canvas, const Offset(50, 36), -0.9, 28, green);
        leaf(canvas, const Offset(50, 36), 0.9, 28, green);
        for (final (x, y, c) in [
          (34.0, 46.0, dark),
          (66.0, 46.0, dark),
          (50.0, 42.0, color),
          (25.0, 68.0, color),
          (75.0, 68.0, color),
          (50.0, 66.0, light),
          (38.0, 80.0, dark),
          (63.0, 80.0, color),
        ]) {
          canvas.drawCircle(Offset(x, y), 13, fill(c));
          canvas.drawCircle(
              Offset(x - 4, y - 4), 3, fill(Colors.white.withAlpha(110)));
        }
      case ProductArt.bottle:
        final body = Path()
          ..moveTo(42, 20)
          ..lineTo(58, 20)
          ..lineTo(58, 32)
          ..quadraticBezierTo(72, 38, 72, 50)
          ..lineTo(72, 84)
          ..quadraticBezierTo(72, 90, 66, 90)
          ..lineTo(34, 90)
          ..quadraticBezierTo(28, 90, 28, 84)
          ..lineTo(28, 50)
          ..quadraticBezierTo(28, 38, 42, 32)
          ..close();
        solid(canvas, body, 60);
        canvas.drawRRect(box(39, 9, 61, 22, 3), fill(dark));
        label(canvas, 28, 52, 72, 80);
      case ProductArt.jar:
        solid(canvas, Path()..addRRect(box(20, 28, 80, 90, 11)), 66);
        canvas.drawRRect(box(24, 14, 76, 30, 4), fill(dark));
        canvas.drawLine(
            const Offset(30, 22), const Offset(70, 22), stroke(light, 1.5));
        label(canvas, 20, 44, 80, 78);
      case ProductArt.pouch:
        final body = Path()
          ..moveTo(26, 12)
          ..lineTo(74, 12)
          ..quadraticBezierTo(73, 50, 80, 86)
          ..quadraticBezierTo(50, 94, 20, 86)
          ..quadraticBezierTo(27, 50, 26, 12);
        solid(canvas, body, 64);
        canvas.drawRect(const Rect.fromLTRB(26, 12, 74, 21), fill(dark));
        label(canvas, 33, 36, 67, 72);
      case ProductArt.carton:
        solid(canvas, Path()..addRect(const Rect.fromLTRB(28, 34, 72, 90)), 60);
        canvas.drawPath(
            Path()
              ..moveTo(28, 34)
              ..lineTo(36, 17)
              ..lineTo(64, 17)
              ..lineTo(72, 34)
              ..close(),
            fill(light));
        canvas.drawRect(const Rect.fromLTRB(35, 9, 65, 18), fill(dark));
        label(canvas, 34, 46, 66, 78);
      case ProductArt.eggs:
        for (final (x, c) in [(28.0, light), (72.0, light), (50.0, color)]) {
          canvas.drawPath(
              Path()
                ..moveTo(x, 26)
                ..cubicTo(x + 13, 26, x + 17, 50, x + 15, 60)
                ..lineTo(x - 15, 60)
                ..cubicTo(x - 17, 50, x - 13, 26, x, 26),
              fill(c));
        }
        canvas.drawPath(
            Path()
              ..moveTo(8, 56)
              ..lineTo(92, 56)
              ..lineTo(84, 88)
              ..lineTo(16, 88)
              ..close(),
            fill(const Color(0xFF8FA39A)));
        label(canvas, 36, 62, 64, 84);
      case ProductArt.tube:
        final body = Path()
          ..moveTo(28, 10)
          ..lineTo(72, 10)
          ..lineTo(64, 76)
          ..lineTo(36, 76)
          ..close();
        solid(canvas, body, 60);
        canvas.drawRect(const Rect.fromLTRB(28, 10, 72, 17), fill(dark));
        canvas.drawRRect(box(38, 75, 62, 91, 3), fill(dark));
        label(canvas, 36, 30, 64, 60);
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.art != art || old.color != color;
}
