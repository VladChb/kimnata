import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../room_colors.dart';
import '../wheel_spin.dart';

/// Колесо вибору з анімацією. Результат уже відомий із [spin],
/// тому на всіх екранах колесо зупиняється на тому самому варіанті.
class WheelView extends StatefulWidget {
  const WheelView({
    super.key,
    required this.items,
    required this.spin,
    required this.size,
    required this.resultStyle,
    this.onSpin,
  });

  /// Варіанти для наступного запуску.
  final List<String> items;
  final WheelSpin? spin;
  final double size;
  final TextStyle? resultStyle;

  /// null на великому екрані: крутить лише ведучий.
  final VoidCallback? onSpin;

  @override
  State<WheelView> createState() => _WheelViewState();
}

class _WheelViewState extends State<WheelView>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: WheelSpin.duration,
  );

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(WheelView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Стан кімнати надходить і тоді, коли хтось зайшов.
    // Заново крутимо лише новий запуск.
    if (oldWidget.spin?.index != widget.spin?.index) _start();
  }

  void _start() {
    final spin = widget.spin;
    // Хто приєднався посеред обертання, бачить його з того самого місця.
    if (spin != null) _controller.forward(from: spin.progress);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final spin = widget.spin;
      final isSpinning = spin != null && _controller.value < 1;
      final angle = spin == null
          ? 0.0
          // Спочатку швидко, а наприкінці повільно.
          : spin.finalAngle * Curves.easeOutCubic.transform(_controller.value);
      return Column(
        spacing: widget.size * 0.05,
        children: [
          CustomPaint(
            size: Size.square(widget.size),
            painter: _WheelPainter(spin?.items ?? widget.items, angle),
          ),
          if (spin != null)
            // liveRegion: програма для незрячих сама прочитає результат.
            Semantics(
              liveRegion: true,
              child: Text(
                isSpinning ? 'Колесо крутиться…' : 'Випало: ${spin.winnerText}',
                textAlign: TextAlign.center,
                style: widget.resultStyle,
              ),
            ),
          if (widget.onSpin case final onSpin?)
            FilledButton(
              onPressed: isSpinning || widget.items.length < 2 ? null : onSpin,
              child: Text(spin == null ? 'Крутити' : 'Крутити ще раз'),
            ),
        ],
      );
    },
  );
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.items, this.angle);

  final List<String> items;
  final double angle;

  /// Перший і останній сектори теж сусіди, тому їхні кольори мають різнитися.
  Color _color(int index) {
    final isLast = index == items.length - 1;
    final shift = isLast && index > 0 && index % optionColors.length == 0;
    return optionColors[(index + (shift ? 2 : 0)) % optionColors.length];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final circle = Rect.fromCircle(center: Offset.zero, radius: radius);
    canvas.save();
    canvas.translate(radius, radius);
    if (items.isEmpty) {
      canvas.drawCircle(
        Offset.zero,
        radius,
        Paint()..color = const Color(0xFF4A2F6E),
      );
    }
    final sweep = items.isEmpty ? 0.0 : 2 * pi / items.length;
    for (final (index, item) in items.indexed) {
      canvas.save();
      // Середина сектора дивиться вправо, а стрілка стоїть угорі.
      canvas.rotate(angle + index * sweep - pi / 2);
      canvas.drawArc(
        circle,
        -sweep / 2,
        sweep,
        true,
        Paint()..color = _color(index),
      );
      final text = TextPainter(
        text: TextSpan(
          text: item,
          style: TextStyle(
            // Тут немає теми застосунку, тому шрифт задаємо самі.
            fontFamily: 'Rubik',
            color: inkColor,
            fontWeight: FontWeight.w600,
            fontSize: min(radius * 0.12, radius * 0.6 * sweep * 0.7),
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: radius * 0.64);
      // До краю лишаємо місце, щоб стрілка не закрила напис.
      text.paint(canvas, Offset(radius * 0.79 - text.width, -text.height / 2));
      text.dispose();
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, radius * 0.1, Paint()..color = inkColor);
    // Стрілка вгорі показує на варіант, який випав.
    canvas.drawPath(
      Path()
        ..moveTo(-radius * 0.09, -radius)
        ..lineTo(radius * 0.09, -radius)
        ..lineTo(0, -radius * 0.82)
        ..close(),
      Paint()..color = Colors.white,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-radius * 0.09, -radius)
        ..lineTo(radius * 0.09, -radius)
        ..lineTo(0, -radius * 0.82)
        ..close(),
      Paint()
        ..color = inkColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.015,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      angle != oldDelegate.angle || items != oldDelegate.items;
}
