import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// In-app Friendify brand mark: the original Friendify logo (speech bubble,
/// heartbeat line and heart) in the jade brand colours.
///
/// The geometry mirrors `assets/branding/friendify_icon.svg` on its 1024 grid,
/// drawn as a vector so it stays crisp at any size.
class FriendifyMark extends StatelessWidget {
  const FriendifyMark({super.key, this.size = 48, this.semanticLabel});

  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: const _FriendifyMarkPainter(),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: mark);
    return Semantics(label: semanticLabel, image: true, child: mark);
  }
}

class _FriendifyMarkPainter extends CustomPainter {
  const _FriendifyMarkPainter();

  static const List<Color> _bubbleColors = [
    Color(0xFF34A982),
    Color(0xFF16715F),
    Color(0xFF0A3A31),
  ];
  static const List<Color> _heartColors = [
    Color(0xFFFFF4E3),
    Color(0xFFEDE3F6),
    Color(0xFFCBBEEC),
  ];
  static const List<double> _stops = [0, 0.48, 1];
  static const Color _band = Color(0xFFF3FAF7);
  static const Color _pulseGlow = Color(0xFFBFE6D9);
  static const Color _pulse = Color(0xFFFFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.shortestSide / 1024);

    final bubble = Path()
      ..moveTo(166, 86)
      ..relativeLineTo(604, 0)
      ..relativeCubicTo(86, 0, 156, 70, 156, 156)
      ..relativeLineTo(0, 394)
      ..relativeCubicTo(0, 86, -70, 156, -156, 156)
      ..lineTo(520, 792)
      ..lineTo(319, 932)
      ..relativeCubicTo(-28, 20, -67, 0, -67, -35)
      ..lineTo(252, 792)
      ..relativeLineTo(-86, 0)
      ..cubicTo(80, 792, 10, 722, 10, 636)
      ..lineTo(10, 242)
      ..cubicTo(10, 156, 80, 86, 166, 86)
      ..close();
    canvas.drawPath(
      bubble,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          const Offset(92, 86),
          const Offset(906, 910),
          _bubbleColors,
          _stops,
        ),
    );

    final band = Path()
      ..moveTo(14, 477)
      ..relativeLineTo(266, 0)
      ..relativeCubicTo(36, 0, 65, 29, 65, 65)
      ..relativeCubicTo(0, 36, -29, 65, -65, 65)
      ..lineTo(14, 607)
      ..close();
    canvas.drawPath(
      band,
      Paint()
        ..isAntiAlias = true
        ..color = _band,
    );

    final pulse = Path()
      ..moveTo(188, 542)
      ..relativeLineTo(122, 0)
      ..relativeLineTo(54, -108)
      ..relativeLineTo(82, 220)
      ..relativeLineTo(62, -178)
      ..relativeLineTo(52, 88)
      ..relativeLineTo(82, 0);
    Paint stroke(Color color, double width) => Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = color;
    canvas.drawPath(pulse, stroke(_pulseGlow, 52));
    canvas.drawPath(pulse, stroke(_pulse, 27));

    final heart = Path()
      ..moveTo(724, 321)
      ..relativeCubicTo(-51, -78, -175, -46, -180, 54)
      ..relativeCubicTo(-6, 100, 114, 165, 184, 242)
      ..relativeCubicTo(72, -75, 193, -142, 185, -242)
      ..relativeCubicTo(-8, -100, -135, -131, -189, -54)
      ..close();
    canvas.drawPath(
      heart,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          const Offset(610, 276),
          const Offset(872, 620),
          _heartColors,
          _stops,
        ),
    );
    canvas.drawPath(
      heart,
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0x29FFFFFF),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_FriendifyMarkPainter oldDelegate) => false;
}
