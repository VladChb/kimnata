import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/system_controller.dart';

/// Записує виклики замість справжніх дій у системі.
class FakeSystemController implements SystemController {
  final calls = <String>[];
  bool fail = false;

  @override
  Future<void> openUrl(Uri url) async {
    if (fail) throw const SystemActionException('open_url_failed');
    calls.add('url $url');
  }

  @override
  Future<void> turnSlide(SlideDirection direction) async =>
      calls.add(direction.name);
}

const port = 3918;

/// Запускає справжній сервер із папки server/.
Future<Process> startServer() async {
  final server = await Process.start(
    'node',
    ['../server/src/main.ts'],
    environment: {
      'PORT': '$port',
      // Пульт не потребує бази, тому адреса може бути недійсною.
      'DATABASE_URL': 'postgres://unused@127.0.0.1:1/unused',
    },
  );
  unawaited(server.stderr.drain<void>());
  final ready = Completer<void>();
  server.stdout.transform(utf8.decoder).listen((text) {
    if (!ready.isCompleted) ready.complete();
  });
  await ready.future.timeout(const Duration(seconds: 15));
  return server;
}

/// Чекає, доки виконається умова, перевіряючи її після кожної зміни.
Future<void> waitUntil(RoomConnection connection, bool Function() condition) {
  final done = Completer<void>();
  void check() {
    if (condition() && !done.isCompleted) done.complete();
  }

  connection.addListener(check);
  check();
  return done.future
      .timeout(const Duration(seconds: 15))
      .whenComplete(() => connection.removeListener(check));
}

void main() {
  late Process server;
  late FakeSystemController system;
  late RoomConnection pc;
  late RoomConnection remote;

  setUp(() async {
    server = await startServer();
    system = FakeSystemController();
    pc = RoomConnection(
      serverUrl: 'http://127.0.0.1:$port',
      role: DeviceRole.pc,
      name: 'ПК',
      systemController: system,
    )..connect();
    remote = RoomConnection(
      serverUrl: 'http://127.0.0.1:$port',
      role: DeviceRole.controller,
      name: 'Пульт',
    )..connect();
    await waitUntil(remote, () => remote.isOnline && remote.pcs.length == 1);
  });

  tearDown(() async {
    pc.dispose();
    remote.dispose();
    server.kill();
    await server.exitCode;
  });

  test('команди проходять через сервер до ПК, а результат назад', () async {
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const SlidesAction(SlideDirection.next));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    await remote.sendAction(
      id,
      OpenUrlAction.tryCreate('https://example.com')!,
    );
    await waitUntil(pc, () => system.calls.length == 2);
    expect(system.calls, ['next', 'url https://example.com']);
  });

  test('зайвий шлях в адресі сервера не заважає підключитися', () async {
    final other = RoomConnection(
      serverUrl: 'http://127.0.0.1:$port/health',
      role: DeviceRole.controller,
      name: 'Пульт 2',
    )..connect();
    addTearDown(other.dispose);
    await waitUntil(other, () => other.isOnline);
    expect(other.pcs, hasLength(1));
  });

  test('пульт бачить помилку, якщо дія на ПК не вдалася', () async {
    system.fail = true;
    await remote.sendAction(
      remote.pcs.single.deviceId,
      OpenUrlAction.tryCreate('https://example.com')!,
    );
    await waitUntil(remote, () => remote.message.startsWith('Помилка'));
    expect(remote.message, 'Помилка: не вдалося відкрити сайт');
  });

  test("без з'єднання команда не відкладається на потім", () async {
    final id = remote.pcs.single.deviceId;
    server.kill();
    await waitUntil(remote, () => !remote.isOnline);
    await remote.sendAction(id, const SlidesAction(SlideDirection.next));
    expect(remote.message, "Немає з'єднання");

    server = await startServer();
    await waitUntil(remote, () => remote.isOnline && remote.pcs.length == 1);
    await remote.sendAction(
      remote.pcs.single.deviceId,
      const SlidesAction(SlideDirection.previous),
    );
    await waitUntil(pc, () => system.calls.isNotEmpty);
    expect(system.calls, ['previous']);
  });
}
