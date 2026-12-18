import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// Малює текст як QR-код.
class QrCodeView extends StatelessWidget {
  const QrCodeView(this.text, {super.key, this.size = 240});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.square(size), painter: _QrPainter(text));
  }
}

/// CustomPainter малює на полотні сам, як OnPaint у WinForms.
class _QrPainter extends CustomPainter {
  _QrPainter(this.text)
    : _image = QrImage(
        QrCode(
          payload: QrPayload.fromString(text),
          errorCorrectLevel: QrErrorCorrectLevel.medium,
        ),
      );

  /// Світле поле навколо коду. Без нього камера не знайде його межі.
  static const _margin = 4;

  final String text;
  final QrImage _image;

  @override
  void paint(Canvas canvas, Size size) {
    final count = _image.moduleCount;
    final cell = size.width / (count + _margin * 2);
    // Код завжди чорний на білому, хоча тема програми темна.
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final dark = Paint()
      ..color = Colors.black
      // Без згладжування між клітинками немає світлих ліній.
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!_image.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (column + _margin) * cell,
            (row + _margin) * cell,
            cell,
            cell,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.text != text;
}
