import 'device_action.dart';

/// Гучність від 0 до 100 і чи вимкнено звук.
typedef Sound = ({int level, bool isMuted});

/// Системні дії на ПК. Для кожної ОС є окрема реалізація.
/// `abstract interface class` у Dart відповідає `interface` у C#.
/// Future у Dart — це Task у C#.
abstract interface class SystemController {
  Future<void> openUrl(Uri url);

  /// Відкриває програму або файл. [path] береться лише зі списку на ПК.
  Future<void> launch(LaunchKind kind, String path);

  Future<void> controlSlides(SlideCommand command);

  Future<void> controlMedia(MediaCommand command);

  Future<void> setVolume(int level);

  Future<void> setMuted(bool isMuted);

  /// Повертає null, якщо гучність дізнатися не вдалося,
  /// наприклад до ПК не під'єднано ні колонок, ні навушників.
  Future<Sound?> readSound();

  Future<void> controlPower(PowerCommand command);

  /// Розгортає застосунок на весь екран для віджета або повертає назад.
  Future<void> showScreen(bool isFull);
}

class SystemActionException implements Exception {
  const SystemActionException(this.message);

  final String message;

  @override
  String toString() => message;
}
