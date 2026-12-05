import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The four-colour Google "G", drawn so no image asset is needed.
class GoogleGMark extends StatelessWidget {
  const GoogleGMark({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _GPainter()),
    );
  }
}

class _GPainter extends CustomPainter {
  const _GPainter();

  static const _blue = Color(0xFF4285F4);
  static const _green = Color(0xFF34A853);
  static const _yellow = Color(0xFFFBBC05);
  static const _red = Color(0xFFEA4335);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = s * 0.2;
    final rect = Rect.fromCircle(
      center: Offset(s / 2, s / 2),
      radius: (s - stroke) / 2,
    );
    double rad(double deg) => deg * math.pi / 180;
    Paint arc(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;

    // Clockwise from the right-hand side; the gap at upper right is the
    // opening of the G.
    canvas.drawArc(rect, rad(0), rad(45), false, arc(_blue));
    canvas.drawArc(rect, rad(45), rad(105), false, arc(_green));
    canvas.drawArc(rect, rad(150), rad(60), false, arc(_yellow));
    canvas.drawArc(rect, rad(210), rad(105), false, arc(_red));
    // The bar of the G.
    canvas.drawRect(
      Rect.fromLTWH(s / 2, s / 2 - stroke / 2, s / 2, stroke),
      Paint()..color = _blue,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
