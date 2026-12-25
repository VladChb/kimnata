import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform.dart';
import '../screen_widget.dart';
import '../weather.dart';
import 'calendar_view.dart';
import 'weather_view.dart';

/// Час годинника, наприклад «09:05».
String clockText(DateTime now) => '${_two(now.hour)}:${_two(now.minute)}';

/// Скільки лишилося на таймері: «4:59» або «1:04:59».
String timerText(int seconds, Duration elapsed) {
  // Округлюємо вгору, щоб таймер на 5 хвилин почався з «5:00».
  final left = seconds - elapsed.inSeconds;
  if (left <= 0) return 'Час вийшов';
  final hours = left ~/ 3600;
  final minutes = left % 3600 ~/ 60;
  return hours > 0
      ? '$hours:${_two(minutes)}:${_two(left % 60)}'
      : '$minutes:${_two(left % 60)}';
}

String _two(int value) => value.toString().padLeft(2, '0');

/// Малює віджет на всю доступну площу.
class WidgetView extends StatefulWidget {
  const WidgetView({
    super.key,
    required this.widget,
    this.photoPath,
    this.loadWeather,
  });

  final ScreenWidget widget;

  /// Шлях до зображення для PhotoWidget.
  final String? photoPath;

  /// Для WeatherWidget. null у попередньому перегляді на пульті.
  final LoadWeather? loadWeather;

  @override
  State<WidgetView> createState() => _WidgetViewState();
}

class _WidgetViewState extends State<WidgetView> {
  // Stopwatch не залежить від годинника пристрою, який можуть перевести.
  final _elapsed = Stopwatch()..start();
  late final Timer _ticker;
  late String _text = _currentText();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final text = _currentText();
      // Перемальовуємо лише тоді, коли текст справді змінився.
      if (text != _text) setState(() => _text = text);
    });
  }

  @override
  void didUpdateWidget(WidgetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Нова команда запускає таймер спочатку.
    if (!identical(oldWidget.widget, widget.widget)) _elapsed.reset();
    _text = _currentText();
  }

  String _currentText() => switch (widget.widget) {
    ClockWidget() => clockText(DateTime.now()),
    TimerWidget(:final seconds) => timerText(seconds, _elapsed.elapsed),
    // Опівночі текст зміниться, і календар перемалюється.
    CalendarWidget() => '${DateUtils.dateOnly(DateTime.now())}',
    WeatherWidget() || PhotoWidget() => '',
  };

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ScreenWidget(:background, :size) = widget.widget;
    // Material, а не ColoredBox: без нього Flutter підкреслює текст жовтим.
    return Material(
      color: rgb(background),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: size.fraction,
          heightFactor: size.fraction,
          child: switch (widget.widget) {
            ClockWidget(:final color) ||
            TimerWidget(:final color) => _buildText(color),
            CalendarWidget(:final color) => CalendarView(
              today: DateTime.now(),
              color: rgb(color),
              background: rgb(background),
            ),
            WeatherWidget(:final city, :final color) => WeatherView(
              city: city,
              color: rgb(color),
              load: widget.loadWeather,
            ),
            PhotoWidget() => _buildPhoto(),
          },
        ),
      ),
    );
  }

  // FittedBox збільшує текст, доки він не займе всю площу.
  Widget _buildText(int color) => FittedBox(
    child: Text(
      _text,
      style: TextStyle(
        color: rgb(color),
        fontWeight: FontWeight.w500,
        // Цифри однакової ширини, щоб текст не стрибав щосекунди.
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );

  Widget _buildPhoto() {
    const problem = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text('Не вдалося відкрити фото'),
    );
    final path = widget.photoPath;
    if (path == null) return problem;
    return photoImage(path, problem);
  }
}

/// Перетворює число 0xRRGGBB на непрозорий колір.
Color rgb(int value) => Color(0xFF000000 | value);
