import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/command_guard.dart';
import 'package:kimnata/linux_uptime.dart';

void main() {
  // Час сервера не збігається з годинником ПК, і це нормально.
  const serverTime = 1800000000000;
  late Duration elapsed;
  late CommandGuard guard;
  late int runs;

  setUp(() {
    elapsed = const Duration(minutes: 3);
    runs = 0;
    guard = CommandGuard(elapsed: () => elapsed)..syncTime(serverTime);
  });

  Future<String?> action() async {
    runs++;
    return null;
  }

  test('команда виконується до завершення строку, але не після', () async {
    elapsed += const Duration(milliseconds: 4999);
    expect(await guard.run('1', serverTime + 5000, action), isNull);
    elapsed += const Duration(milliseconds: 1);
    expect(await guard.run('2', serverTime + 5000, action), 'expired');
    expect(runs, 1);
  });

  test('повтор повертає попередній результат, зокрема помилку', () async {
    Future<String?> failing() async {
      runs++;
      return 'open_url_failed';
    }

    const expiresAt = serverTime + 5000;
    expect(await guard.run('1', expiresAt, failing), 'open_url_failed');
    // Навіть якщо сервер дав повтору новий строк.
    elapsed += const Duration(minutes: 1);
    expect(await guard.run('1', expiresAt + 60000, failing), 'open_url_failed');
    expect(runs, 1);
  });

  test('повтор під час виконання не запускає дію вдруге', () async {
    final finish = Completer<String?>();
    Future<String?> slow() {
      runs++;
      return finish.future;
    }

    final first = guard.run('1', serverTime + 5000, slow);
    final second = guard.run('1', serverTime + 5000, slow);
    finish.complete(null);
    expect(await Future.wait([first, second]), [null, null]);
    expect(runs, 1);
  });

  test('після перепідключення час звіряється знову', () async {
    elapsed += const Duration(hours: 2);
    final newServerTime = serverTime + const Duration(hours: 5).inMilliseconds;
    guard.syncTime(newServerTime);
    expect(await guard.run('1', newServerTime + 5000, action), isNull);
    expect(await guard.run('2', serverTime + 5000, action), 'expired');
  });

  test('час від увімкнення Linux читається з /proc/uptime', () {
    expect(
      parseUptime('12345.67 45678.90\n'),
      const Duration(seconds: 12345, milliseconds: 670),
    );
  });

  test('доки час сервера невідомий, команди не виконуються', () async {
    final unsynced = CommandGuard(elapsed: () => elapsed);
    expect(await unsynced.run('1', serverTime + 5000, action), 'expired');
    expect(runs, 0);
  });

  test("пам'ять не росте безмежно, але останні 200 команд пам'ятає", () async {
    for (var i = 0; i <= 200; i++) {
      await guard.run('$i', serverTime + 5000, action);
    }
    expect(runs, 201);
    await guard.run('1', serverTime + 5000, action);
    expect(runs, 201);
    await guard.run('0', serverTime + 5000, action);
    expect(runs, 202);
  });
}
