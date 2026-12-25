import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../error_text.dart';
import '../weather.dart';

/// Вміст віджета «Погода». Сам оновлює дані, поки його видно.
class WeatherView extends StatefulWidget {
  const WeatherView({
    super.key,
    required this.city,
    required this.color,
    required this.load,
  });

  final String city;
  final Color color;

  /// null у попередньому перегляді на пульті: погоду питає лише пристрій.
  final LoadWeather? load;

  @override
  State<WeatherView> createState() => _WeatherViewState();
}

class _WeatherViewState extends State<WeatherView> {
  static const _freshFor = Duration(minutes: 15);

  Weather? _weather;
  String? _error;
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _load();
    // Щохвилини: оновити вік даних або спробувати ще раз.
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      final weather = _weather;
      if (weather == null || weather.age > _freshFor) {
        _load();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void didUpdateWidget(WeatherView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.city == widget.city) return;
    _weather = null;
    _error = null;
    _load();
  }

  Future<void> _load() async {
    final city = widget.city;
    final reply = await widget.load?.call(city);
    // Поки чекали, могли вибрати інше місто.
    if (reply == null || !mounted || city != widget.city) return;
    setState(() {
      // Після збою лишаємо останні дані: їхній вік видно на екрані.
      _weather = reply.weather ?? _weather;
      _error = reply.error;
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    final error = _error;
    final style = TextStyle(color: widget.color, fontSize: 28);
    if (weather == null) {
      final text = widget.load == null
          ? 'Погоду покаже сам пристрій'
          : error == null
          ? 'Завантаження…'
          : 'Помилка: ${errorText(error)}';
      return FittedBox(
        child: Text(
          '${widget.city}\n$text',
          textAlign: TextAlign.center,
          style: style,
        ),
      );
    }
    final (:text, :icon) = weatherLook(weather.code);
    return FittedBox(
      child: DefaultTextStyle.merge(
        style: style,
        child: Column(
          children: [
            Text(weather.city),
            Row(
              spacing: 24,
              children: [
                Icon(icon, color: widget.color, size: 110),
                Text(
                  '${weather.temperature}°',
                  style: const TextStyle(
                    fontSize: 120,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            Text('$text, від ${weather.min}° до ${weather.max}°'),
            // Ліцензія даних CC BY 4.0 вимагає назвати джерело.
            Text(
              '${ageText(weather.age)} · дані Open-Meteo.com',
              style: const TextStyle(fontSize: 18),
            ),
          ],
        ),
      ),
    );
  }
}
