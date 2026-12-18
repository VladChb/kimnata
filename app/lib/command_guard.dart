import 'dart:io';

import 'linux_uptime.dart';

/// Стежить, щоб ПК не виконав команду двічі або із запізненням.
class CommandGuard {
  /// [elapsed] у тестах замінює справжній секундомір.
  CommandGuard({Duration Function()? elapsed})
    : _elapsed =
          elapsed ??
          // У Linux Stopwatch стоїть, поки ПК спить, і після пробудження
          // прострочена команда здавалася б свіжою.
          (Platform.isLinux ? readLinuxUptime : _startStopwatch());

  static const _maxRemembered = 200;

  final Duration Function() _elapsed;

  /// Різниця між часом сервера й нашим секундоміром.
  /// null, доки сервер не повідомив свій час.
  int? _offset;

  /// Результати останніх команд за їхнім номером. Map у Dart зберігає
  /// порядок додавання, тому першою завжди стоїть найстаріша.
  final _results = <String, Future<String?>>{};

  static Duration Function() _startStopwatch() {
    // Не годинник ПК: той може відставати або змінитися під час роботи.
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// [serverTime] і [expiresAt] нижче — мілісекунди за годинником сервера.
  void syncTime(int serverTime) =>
      _offset = serverTime - _elapsed().inMilliseconds;

  /// Виконує [action] або повертає код помилки, якщо команда запізнилася.
  /// Для повторної команди повертає результат першої.
  Future<String?> run(
    String commandId,
    int expiresAt,
    Future<String?> Function() action,
  ) {
    final previous = _results[commandId];
    if (previous != null) return previous;

    final offset = _offset;
    if (offset == null || _elapsed().inMilliseconds + offset >= expiresAt) {
      return Future.value('expired');
    }

    if (_results.length >= _maxRemembered) _results.remove(_results.keys.first);
    // Запам'ятовуємо одразу, а не після завершення: повтор може прийти,
    // поки перша команда ще виконується.
    return _results[commandId] = action();
  }
}
