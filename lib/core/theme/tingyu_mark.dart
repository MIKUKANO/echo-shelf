import 'package:flutter/material.dart';

/// The launcher foreground in a 108-unit Android adaptive icon viewport.
class TingyuMark extends StatelessWidget {
  const TingyuMark({super.key, this.size = 30});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
      dimension: size, child: const CustomPaint(painter: _MarkPainter()));
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(0, 0, 108, 108), const Radius.circular(25)),
        Paint()..color = const Color(0xff103550));
    canvas.translate(54, 54);
    canvas.scale(1.2);
    canvas.translate(-54, -54);
    final paper = Paint()..color = const Color(0xfff7fbff);
    final mint = Paint()..color = const Color(0xff70ddd0);
    canvas.drawPath(
        Path()
          ..moveTo(25, 40)
          ..cubicTo(35, 40, 44, 43, 51, 50)
          ..lineTo(51, 68)
          ..cubicTo(44, 62, 35, 59, 25, 59)
          ..close(),
        paper);
    canvas.drawPath(
        Path()
          ..moveTo(83, 40)
          ..cubicTo(73, 40, 64, 43, 57, 50)
          ..lineTo(57, 68)
          ..cubicTo(64, 62, 73, 59, 83, 59)
          ..close(),
        mint);
    canvas.drawPath(
        Path()
          ..moveTo(25, 64)
          ..cubicTo(37, 64, 46, 68, 54, 75)
          ..cubicTo(62, 68, 71, 64, 83, 64)
          ..lineTo(83, 69)
          ..cubicTo(72, 69, 64, 73, 56, 80)
          ..quadraticBezierTo(54, 82, 52, 80)
          ..cubicTo(44, 73, 36, 69, 25, 69)
          ..close(),
        paper);
    for (final x in [41.0, 62.0]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, 29.5, 5, 10), const Radius.circular(2.5)),
          mint);
    }
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(51.5, 23.5, 5, 20), const Radius.circular(2.5)),
        paper);
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}
