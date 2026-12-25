/// Розмір віджета: яку частину екрана він займає.
enum WidgetSize {
  small('Малий', 0.35),
  medium('Середній', 0.6),
  large('Великий', 0.9);

  const WidgetSize(this.label, this.fraction);

  final String label;
  final double fraction;
}

/// Що показати на весь екран пристрою. Колір — число 0xRRGGBB.
sealed class ScreenWidget {
  const ScreenWidget({required this.background, required this.size});

  static const defaultClock = ClockWidget(
    color: 0xFFFFFF,
    background: 0x2B1D45,
    size: WidgetSize.large,
  );

  final int background;
  final WidgetSize size;

  Map<String, Object> toJson();

  Map<String, Object> _style() => {
    'background': _colorText(background),
    'size': size.name,
  };

  /// Повертає null, якщо дані не відповідають протоколу.
  static ScreenWidget? tryParse(Object? json) {
    if (json case {
      'kind': final String kind,
      'background': final String backgroundText,
      'size': final String sizeName,
    }) {
      final background = _parseColor(backgroundText);
      final color = _parseColor(json['color']);
      final size = WidgetSize.values.asNameMap()[sizeName];
      if (background == null || size == null) return null;
      switch (kind) {
        case 'clock' when json.length == 4 && color != null:
          return ClockWidget(color: color, background: background, size: size);
        case 'timer' when json.length == 5 && color != null:
          final seconds = json['seconds'];
          if (seconds is! int || seconds < 1) return null;
          if (seconds > TimerWidget.maxSeconds) return null;
          return TimerWidget(
            seconds: seconds,
            color: color,
            background: background,
            size: size,
          );
        case 'calendar' when json.length == 4 && color != null:
          return CalendarWidget(
            color: color,
            background: background,
            size: size,
          );
        case 'weather' when json.length == 5 && color != null:
          final city = json['city'];
          if (city is! String || !WeatherWidget.isCity(city)) return null;
          return WeatherWidget(
            city: city,
            color: color,
            background: background,
            size: size,
          );
        case 'photo' when json.length == 4:
          final fileId = json['fileId'];
          if (fileId is! String) return null;
          return PhotoWidget(
            fileId: fileId,
            background: background,
            size: size,
          );
      }
    }
    return null;
  }
}

class ClockWidget extends ScreenWidget {
  const ClockWidget({
    required this.color,
    required super.background,
    required super.size,
  });

  final int color;

  @override
  Map<String, Object> toJson() => {
    'kind': 'clock',
    'color': _colorText(color),
    ..._style(),
  };
}

class TimerWidget extends ScreenWidget {
  const TimerWidget({
    required this.seconds,
    required this.color,
    required super.background,
    required super.size,
  });

  /// Доба.
  static const maxSeconds = 86400;

  final int seconds;
  final int color;

  @override
  Map<String, Object> toJson() => {
    'kind': 'timer',
    'seconds': seconds,
    'color': _colorText(color),
    ..._style(),
  };
}

/// Поточний місяць із позначеним сьогоднішнім днем.
class CalendarWidget extends ScreenWidget {
  const CalendarWidget({
    required this.color,
    required super.background,
    required super.size,
  });

  final int color;

  @override
  Map<String, Object> toJson() => {
    'kind': 'calendar',
    'color': _colorText(color),
    ..._style(),
  };
}

/// Погода в місті. Саму погоду пристрій питає в сервера.
class WeatherWidget extends ScreenWidget {
  const WeatherWidget({
    required this.city,
    required this.color,
    required super.background,
    required super.size,
  });

  final String city;
  final int color;

  static bool isCity(String text) =>
      text.trim().isNotEmpty &&
      text.length <= 60 &&
      !text.contains(RegExp(r'[\x00-\x1F\x7F-\x9F]'));

  @override
  Map<String, Object> toJson() => {
    'kind': 'weather',
    'city': city,
    'color': _colorText(color),
    ..._style(),
  };
}

class PhotoWidget extends ScreenWidget {
  const PhotoWidget({
    required this.fileId,
    required super.background,
    required super.size,
  });

  /// Номер зображення у списку на самому пристрої.
  final String fileId;

  @override
  Map<String, Object> toJson() => {
    'kind': 'photo',
    'fileId': fileId,
    ..._style(),
  };
}

final _colorPattern = RegExp(r'^#[0-9A-F]{6}$');

int? _parseColor(Object? text) => text is String && _colorPattern.hasMatch(text)
    ? int.parse(text.substring(1), radix: 16)
    : null;

String _colorText(int color) =>
    '#${color.toRadixString(16).padLeft(6, '0').toUpperCase()}';
