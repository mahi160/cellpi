import 'package:material_ui/material_ui.dart';

class SignalMark extends StatelessWidget {
  const SignalMark({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(26),
    painter: _SignalPainter(Theme.of(context).colorScheme.primary),
  );
}

class _SignalPainter extends CustomPainter {
  const _SignalPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);
    final bubble = Path()
      ..moveTo(8, 4)
      ..lineTo(20, 4)
      ..quadraticBezierTo(25, 4, 25, 9)
      ..lineTo(25, 16)
      ..quadraticBezierTo(25, 21, 20, 21)
      ..lineTo(12, 21)
      ..lineTo(6, 25)
      ..lineTo(6, 20)
      ..quadraticBezierTo(3, 19, 3, 16)
      ..lineTo(3, 9)
      ..quadraticBezierTo(3, 4, 8, 4)
      ..close();
    final route = Path()
      ..moveTo(9, 15)
      ..lineTo(12, 15)
      ..lineTo(16, 10)
      ..lineTo(19, 10);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(bubble, stroke);
    canvas.drawPath(route, stroke);
    final ink = Paint()..color = color;
    canvas.drawCircle(const Offset(9, 15), 2, ink);
    canvas.drawCircle(const Offset(19, 10), 2, ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignalPainter oldDelegate) => oldDelegate.color != color;
}
