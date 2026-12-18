import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../template.dart';

/// Намальована кімната. Світло, небо й екрани залежать від [scene].
class RoomView extends StatelessWidget {
  const RoomView({
    super.key,
    required this.scene,
    required this.hasPc,
    required this.hasScreen,
  });

  final RoomScene scene;

  /// Чи є онлайн хоч один ПК: тоді світиться екран ноутбука.
  final bool hasPc;

  /// Чи є онлайн телефон або планшет у ролі екрана.
  final bool hasScreen;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Кімната: ${scene.label.toLowerCase()}',
    image: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: AspectRatio(
        aspectRatio: _RoomPainter.size.aspectRatio,
        // Плавно замінює старий малюнок новим.
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          child: SizedBox.expand(
            key: ValueKey((scene, hasPc, hasScreen)),
            child: CustomPaint(
              painter: _RoomPainter(scene, hasPc: hasPc, hasScreen: hasScreen),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Кольори одного вигляду. [shade] — наскільки темно в кімнаті, від 0 до 1.
typedef _Look = ({
  Color skyTop,
  Color skyBottom,
  bool isNight,
  bool isLampOn,
  double shade,
});

_Look _lookOf(RoomScene scene) => switch (scene) {
  RoomScene.day => (
    skyTop: const Color(0xFF7CC3E3),
    skyBottom: const Color(0xFFFFE9D2),
    isNight: false,
    isLampOn: false,
    shade: 0,
  ),
  RoomScene.defence => (
    skyTop: const Color(0xFF7CC3E3),
    skyBottom: const Color(0xFFFFC04D),
    isNight: false,
    isLampOn: true,
    shade: 0.1,
  ),
  RoomScene.cinema => (
    skyTop: const Color(0xFF4A2F6E),
    skyBottom: const Color(0xFFF0765A),
    isNight: true,
    isLampOn: false,
    shade: 0.5,
  ),
  RoomScene.study => (
    skyTop: const Color(0xFFF0765A),
    skyBottom: const Color(0xFFFFC58F),
    isNight: false,
    isLampOn: true,
    shade: 0.25,
  ),
  RoomScene.night => (
    skyTop: const Color(0xFF1B1030),
    skyBottom: const Color(0xFF4A2F6E),
    isNight: true,
    isLampOn: false,
    shade: 0.65,
  ),
};

class _RoomPainter extends CustomPainter {
  _RoomPainter(this.scene, {required this.hasPc, required this.hasScreen});

  /// Малюємо в цих координатах, а потім масштабуємо під екран.
  static const size = Size(400, 280);

  static const _dark = Color(0xFF1B1030);
  static const _coral = Color(0xFFF0765A);
  static const _yellow = Color(0xFFFFC04D);
  static const _blue = Color(0xFF7CC3E3);
  static const _light = Color(0xFFFFE9D2);
  static const _lilac = Color(0xFFCFC4E8);
  static const _wood = Color(0xFFFFC58F);

  final RoomScene scene;
  final bool hasPc;
  final bool hasScreen;

  @override
  void paint(Canvas canvas, Size target) {
    canvas.scale(target.width / size.width, target.height / size.height);
    final look = _lookOf(scene);

    _box(canvas, const Rect.fromLTWH(0, 0, 400, 225), const Color(0xFF6A4A96));
    _box(canvas, const Rect.fromLTWH(0, 225, 400, 55), const Color(0xFF3A2459));
    _paintFurniture(canvas);
    // Темрява лягає на меблі, але не на те, що світиться саме.
    _box(canvas, Offset.zero & size, _dark.withValues(alpha: look.shade));
    _paintWindow(canvas, look);
    _paintLamp(canvas, look.isLampOn);
    _paintLaptop(canvas);
    _paintTablet(canvas);
    _paintPc(canvas);
  }

  void _box(Canvas canvas, Rect rect, Color color, [double radius = 0]) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        Paint()..color = color,
      );

  void _paintFurniture(Canvas canvas) {
    // Полиця.
    _box(canvas, const Rect.fromLTWH(262, 108, 112, 7), _wood, 3);
    // Стіл.
    _box(canvas, const Rect.fromLTWH(48, 182, 304, 11), _wood, 4);
    _box(canvas, const Rect.fromLTWH(64, 193, 9, 62), _coral, 3);
    _box(canvas, const Rect.fromLTWH(327, 193, 9, 62), _coral, 3);
  }

  void _paintWindow(Canvas canvas, _Look look) {
    const frame = Rect.fromLTWH(36, 28, 122, 100);
    const glass = Rect.fromLTWH(42, 34, 110, 88);
    _box(canvas, frame, _lilac, 8);
    canvas.drawRect(
      glass,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [look.skyTop, look.skyBottom],
        ).createShader(glass),
    );
    final paint = Paint()..color = look.isNight ? _light : _yellow;
    canvas.drawCircle(const Offset(126, 58), look.isNight ? 9 : 12, paint);
    if (look.isNight) {
      for (final star in const [
        Offset(56, 48),
        Offset(74, 66),
        Offset(88, 44),
        Offset(62, 88),
        Offset(108, 82),
      ]) {
        canvas.drawCircle(star, 1.6, paint);
      }
    }
    // Рама ділить скло на чотири частини.
    _box(canvas, const Rect.fromLTWH(95, 34, 4, 88), _lilac);
    _box(canvas, const Rect.fromLTWH(42, 76, 110, 4), _lilac);
  }

  void _paintLamp(Canvas canvas, bool isOn) {
    if (isOn) {
      final light = Path()
        ..moveTo(88, 148)
        ..lineTo(112, 148)
        ..lineTo(148, 182)
        ..lineTo(56, 182)
        ..close();
      canvas.drawPath(light, Paint()..color = _yellow.withValues(alpha: 0.45));
    }
    _box(canvas, const Rect.fromLTWH(84, 177, 32, 5), _coral, 2);
    _box(canvas, const Rect.fromLTWH(98, 146, 4, 32), _coral);
    final shade = Path()
      ..moveTo(90, 126)
      ..lineTo(110, 126)
      ..lineTo(120, 148)
      ..lineTo(80, 148)
      ..close();
    canvas.drawPath(shade, Paint()..color = isOn ? _yellow : _coral);
  }

  void _paintLaptop(Canvas canvas) {
    const display = Rect.fromLTWH(168, 120, 92, 56);
    _box(canvas, display.inflate(4), _dark, 6);
    _box(canvas, const Rect.fromLTWH(154, 178, 120, 5), _lilac, 2);
    if (!hasPc) return _box(canvas, display, const Color(0xFF2B1D45), 3);

    switch (scene) {
      case RoomScene.day:
        _box(canvas, display, _blue, 3);
        _box(canvas, const Rect.fromLTWH(176, 130, 12, 12), _light, 3);
        _box(canvas, const Rect.fromLTWH(176, 148, 12, 12), _yellow, 3);
      case RoomScene.defence:
        // Слайд із заголовком і діаграмою.
        _box(canvas, display, Colors.white, 3);
        _box(canvas, const Rect.fromLTWH(176, 127, 50, 5), _dark, 2);
        for (final (index, height) in const [12.0, 20.0, 28.0].indexed) {
          _box(
            canvas,
            Rect.fromLTWH(184 + index * 22, 170 - height, 14, height),
            const [_coral, _yellow, _blue][index],
            2,
          );
        }
      case RoomScene.cinema:
        _box(canvas, display, _dark, 3);
        final play = Path()
          ..moveTo(205, 136)
          ..lineTo(227, 148)
          ..lineTo(205, 160)
          ..close();
        canvas.drawPath(play, Paint()..color = _coral);
      case RoomScene.study:
        _box(canvas, display, _light, 3);
        for (final (index, width) in const [70.0, 58.0, 74.0, 40.0].indexed) {
          _box(
            canvas,
            Rect.fromLTWH(177, 130 + index * 10, width, 4),
            _dark,
            2,
          );
        }
      case RoomScene.night:
        _box(canvas, display, const Color(0xFF2B1D45), 3);
        canvas.drawCircle(const Offset(214, 148), 3, Paint()..color = _lilac);
    }
  }

  void _paintTablet(Canvas canvas) {
    const display = Rect.fromLTWH(288, 64, 60, 40);
    _box(canvas, display.inflate(4), _dark, 6);
    final background = hasScreen ? _light : const Color(0xFF2B1D45);
    _box(canvas, display, background, 3);
    if (!hasScreen) return;

    // Годинник зі стрілками.
    final line = Paint()
      ..color = _dark
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final center = display.center;
    canvas.drawCircle(center, 15, line);
    for (final (angle, length) in const [(-pi / 2, 10.0), (pi / 6, 7.0)]) {
      canvas.drawLine(
        center,
        center + Offset.fromDirection(angle, length),
        line,
      );
    }
  }

  void _paintPc(Canvas canvas) {
    _box(canvas, const Rect.fromLTWH(270, 200, 40, 56), _dark, 5);
    _box(canvas, const Rect.fromLTWH(277, 208, 26, 4), _lilac, 2);
    _box(canvas, const Rect.fromLTWH(277, 216, 26, 4), _lilac, 2);
    canvas.drawCircle(
      const Offset(290, 242),
      4,
      Paint()..color = hasPc ? _yellow : const Color(0xFF6A4A96),
    );
  }

  @override
  bool shouldRepaint(_RoomPainter oldDelegate) =>
      scene != oldDelegate.scene ||
      hasPc != oldDelegate.hasPc ||
      hasScreen != oldDelegate.hasScreen;
}

/// Значок шаблону на кнопках.
IconData sceneIcon(RoomScene scene) => switch (scene) {
  RoomScene.day => Icons.wb_sunny,
  RoomScene.defence => Icons.co_present,
  RoomScene.cinema => Icons.movie,
  RoomScene.study => Icons.menu_book,
  RoomScene.night => Icons.nightlight_round,
};
