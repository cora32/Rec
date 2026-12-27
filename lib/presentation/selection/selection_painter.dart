import 'package:material_ui/material_ui.dart';

const accent = Color(0xFF39E4BF);
const panel = Color(0xFF12191F);

class SelectionPainter extends CustomPainter {
  const SelectionPainter(this.selection);
  final Rect? selection;

  @override
  void paint(Canvas canvas, Size size) {
    final cutout = selection;
    final shadow = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (cutout != null) shadow.addRect(cutout);
    canvas.drawPath(shadow, Paint()..color = const Color(0x74060B12));
    if (cutout == null) return;
    canvas.drawRect(
      cutout,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    for (final corner in [
      cutout.topLeft,
      cutout.topRight,
      cutout.bottomLeft,
      cutout.bottomRight,
    ]) {
      canvas.drawRect(
        Rect.fromCenter(center: corner, width: 6, height: 6),
        Paint()..color = accent,
      );
    }
  }

  @override
  bool shouldRepaint(SelectionPainter oldDelegate) =>
      selection != oldDelegate.selection;
}
