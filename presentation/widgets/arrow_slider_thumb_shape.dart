import 'package:flutter/material.dart';

class ArrowSliderThumbShape extends SliderComponentShape {
  final bool isDragging;
  final double thumbWidth;
  final double thumbHeight;

  const ArrowSliderThumbShape({
    this.isDragging = false,
    this.thumbWidth = 32.0,
    this.thumbHeight = 40.0,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) {
    return Size(thumbWidth, thumbHeight);
  }

  @override
  void paint(
      PaintingContext context,
      Offset center, {
        required Animation<double> activationAnimation,
        required Animation<double> enableAnimation,
        required bool isDiscrete,
        required TextPainter labelPainter,
        required RenderBox parentBox,
        required SliderThemeData sliderTheme,
        required TextDirection textDirection,
        required double value,
        required double textScaleFactor,
        required Size sizeWithOverflow,
      }) {
    final Canvas canvas = context.canvas;
    final Color backgroundColor =
    isDragging ? sliderTheme.thumbColor! : Colors.white;
    final Color arrowColor =
    isDragging ? Colors.white : sliderTheme.thumbColor!;

    final backgroundPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;

    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);

    final rect = Rect.fromCenter(
      center: center,
      width: thumbHeight,
      height: thumbWidth,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4.0));

    canvas.drawRRect(rrect, shadowPaint);
    canvas.drawRRect(rrect, backgroundPaint);

    final arrowPaint = Paint()
      ..color = arrowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final double arrowBoxWidth = thumbHeight / 2;
    final double arrowBoxHeight = thumbWidth / 2;

    final Path pathRight = Path();
    pathRight.moveTo(
        center.dx + arrowBoxWidth * 0.2, center.dy - arrowBoxHeight / 2);
    pathRight.lineTo(center.dx + arrowBoxWidth * 0.6, center.dy);
    pathRight.lineTo(
        center.dx + arrowBoxWidth * 0.2, center.dy + arrowBoxHeight / 2);
    canvas.drawPath(pathRight, arrowPaint);

    final Path pathLeft = Path();
    pathLeft.moveTo(
        center.dx - arrowBoxWidth * 0.2, center.dy - arrowBoxHeight / 2);
    pathLeft.lineTo(center.dx - arrowBoxWidth * 0.6, center.dy);
    pathLeft.lineTo(
        center.dx - arrowBoxWidth * 0.2, center.dy + arrowBoxHeight / 2);
    canvas.drawPath(pathLeft, arrowPaint);
  }
}