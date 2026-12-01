part of 'daily_log_input_sections.dart';

class _WaterArtwork extends StatelessWidget {
  const _WaterArtwork({this.grouped = false, this.illustrationSize, super.key});

  final bool grouped;
  final Size? illustrationSize;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size:
            illustrationSize ??
            (grouped ? const Size(64, 52) : const Size.square(40)),
        painter: _WaterBottlePainter(
          grouped: grouped,
          dark: dark,
          highContrast: highContrast,
        ),
      ),
    );
  }
}

class _WaterBottlePainter extends CustomPainter {
  const _WaterBottlePainter({
    required this.grouped,
    required this.dark,
    required this.highContrast,
  });

  final bool grouped;
  final bool dark;
  final bool highContrast;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    final glow = Paint()
      ..color = dark ? const Color(0xFF183956) : const Color(0xFFE5F3FF);
    canvas.drawOval(const Rect.fromLTWH(2, 2, 60, 60), glow);
    if (grouped) {
      _paintBottle(canvas, offset: const Offset(7, 17), scale: .75);
      _paintBottle(canvas, offset: const Offset(35, 17), scale: .75);
    }
    _paintBottle(canvas, offset: const Offset(18, 5), scale: 1);
    canvas.restore();
  }

  void _paintBottle(
    Canvas canvas, {
    required Offset offset,
    required double scale,
  }) {
    const bodyRect = Rect.fromLTWH(1, 7, 26, 47);
    final outline = dark ? const Color(0xFF8FD1FF) : const Color(0xFF145698);
    final body = Path()
      ..moveTo(9, 7)
      ..lineTo(19, 7)
      ..lineTo(19, 13)
      ..quadraticBezierTo(27, 16, 27, 24)
      ..lineTo(27, 48)
      ..quadraticBezierTo(27, 54, 21, 54)
      ..lineTo(7, 54)
      ..quadraticBezierTo(1, 54, 1, 48)
      ..lineTo(1, 24)
      ..quadraticBezierTo(1, 16, 9, 13)
      ..close();

    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    canvas.drawPath(
      body,
      Paint()..color = dark ? const Color(0xFF244B73) : const Color(0xFFF5FBFF),
    );
    canvas.save();
    canvas.clipPath(body);
    final water = Path()
      ..moveTo(0, 30)
      ..cubicTo(8, 24, 16, 33, 28, 26)
      ..lineTo(28, 55)
      ..lineTo(0, 55)
      ..close();
    canvas.drawPath(
      water,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF8CDFFC), Color(0xFF298EF0), Color(0xFF145BB3)],
        ).createShader(bodyRect),
    );
    final mark = Paint()
      ..color = const Color(0xFFEAF7FF)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final y in [35.0, 40.0, 45.0]) {
      canvas.drawLine(Offset(19, y), Offset(23, y), mark);
    }
    canvas.restore();
    canvas.drawPath(
      body,
      Paint()
        ..color = outline
        ..strokeWidth = highContrast ? 2.7 : 2
        ..style = PaintingStyle.stroke,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(7, 2, 14, 8),
        const Radius.circular(2.5),
      ),
      Paint()..color = outline,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaterBottlePainter oldDelegate) =>
      oldDelegate.grouped != grouped ||
      oldDelegate.dark != dark ||
      oldDelegate.highContrast != highContrast;
}
