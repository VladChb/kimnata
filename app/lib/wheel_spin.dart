import 'dart:math';

/// Запуск колеса вибору. Переможця вже вибрав сервер.
class WheelSpin {
  WheelSpin({
    required this.index,
    required this.items,
    required this.winner,
    required this.elapsedMs,
  });

  /// Стільки крутиться колесо. Те саме число є на сервері (SPIN_MS).
  static const duration = Duration(seconds: 5);
  static const _fullTurns = 6;

  final int index;
  final List<String> items;

  /// Номер варіанта, який випав.
  final int winner;

  /// Скільки минуло від запуску, коли надійшов стан.
  final int elapsedMs;

  final _age = Stopwatch()..start();

  String get winnerText => items[winner];

  /// Яка частина анімації вже минула: від 0 до 1.
  double get progress =>
      min(1, (elapsedMs + _age.elapsedMilliseconds) / duration.inMilliseconds);

  /// Кут, на якому колесо зупиняється: середина сектора переможця
  /// під стрілкою. Сектор 0 спочатку стоїть просто під нею.
  double get finalAngle => 2 * pi * _fullTurns - winner * 2 * pi / items.length;

  static WheelSpin? tryParse(Object? json) {
    if (json
        case {
          'index': final int index,
          'items': final List<Object?> items,
          'winner': final int winner,
          'elapsedMs': final int elapsedMs,
        }
        when winner >= 0 && winner < items.length && elapsedMs >= 0) {
      final names = items.whereType<String>().toList();
      if (names.length != items.length) return null;
      return WheelSpin(
        index: index,
        items: names,
        winner: winner,
        elapsedMs: elapsedMs,
      );
    }
    return null;
  }
}
