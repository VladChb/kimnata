import 'package:material_ui/material_ui.dart';

/// Погода від сервера. Він бере її з Open-Meteo.
class Weather {
  Weather({
    required this.city,
    required this.temperature,
    required this.min,
    required this.max,
    required this.code,
    required this.ageMs,
  });

  final String city;
  final int temperature;
  final int min;
  final int max;

  /// Код погоди за таблицею WMO.
  final int code;

  /// Скільки минуло від оновлення, коли надійшла відповідь.
  final int ageMs;

  final _sinceReceived = Stopwatch()..start();

  Duration get age => Duration(milliseconds: ageMs) + _sinceReceived.elapsed;

  static Weather? tryParse(Object? json) {
    if (json case {
      'city': final String city,
      'temperature': final int temperature,
      'min': final int min,
      'max': final int max,
      'code': final int code,
      'ageMs': final int ageMs,
    }) {
      return Weather(
        city: city,
        temperature: temperature,
        min: min,
        max: max,
        code: code,
        ageMs: ageMs,
      );
    }
    return null;
  }
}

/// Одне з двох: погода або код помилки.
typedef WeatherReply = ({Weather? weather, String? error});

typedef LoadWeather = Future<WeatherReply> Function(String city);

/// Опис і значок за кодом WMO: https://open-meteo.com/en/docs
({String text, IconData icon}) weatherLook(int code) => switch (code) {
  0 => (text: 'Ясно', icon: Icons.wb_sunny),
  1 || 2 => (text: 'Мінлива хмарність', icon: Icons.wb_cloudy),
  3 => (text: 'Хмарно', icon: Icons.cloud),
  45 || 48 => (text: 'Туман', icon: Icons.foggy),
  >= 51 && <= 57 => (text: 'Мряка', icon: Icons.grain),
  >= 61 && <= 67 => (text: 'Дощ', icon: Icons.water_drop),
  >= 71 && <= 77 || 85 || 86 => (text: 'Сніг', icon: Icons.ac_unit),
  >= 80 && <= 82 => (text: 'Злива', icon: Icons.water_drop),
  >= 95 && <= 99 => (text: 'Гроза', icon: Icons.thunderstorm),
  _ => (text: 'Погода невідома', icon: Icons.thermostat),
};

String ageText(Duration age) => switch (age) {
  Duration(inMinutes: < 1) => 'Оновлено щойно',
  Duration(inHours: < 1) => 'Оновлено ${age.inMinutes} хв тому',
  Duration(inDays: < 1) => 'Оновлено ${age.inHours} год тому',
  _ => 'Оновлено ${age.inDays} дн тому',
};
