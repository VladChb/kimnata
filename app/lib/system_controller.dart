import 'device_action.dart';

/// Системні дії на ПК. Для кожної ОС є окрема реалізація.
/// `abstract interface class` у Dart відповідає `interface` у C#.
/// Future у Dart — це Task у C#.
abstract interface class SystemController {
  Future<void> openUrl(Uri url);

  Future<void> controlSlides(SlideCommand command);

  Future<void> controlMedia(MediaCommand command);
}

class SystemActionException implements Exception {
  const SystemActionException(this.message);

  final String message;

  @override
  String toString() => message;
}
