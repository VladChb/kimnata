import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/device_action.dart';
import 'package:kimnata/launch_items.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/screen_widget.dart';
import 'package:kimnata/system_controller.dart';

import 'fakes.dart';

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
  Future<void> launch(LaunchKind kind, String path) async =>
      calls.add('${kind.name} $path');

  @override
  Future<void> controlSlides(SlideCommand command) async =>
      calls.add(command.name);

  @override
  Future<void> controlMedia(MediaCommand command) async =>
      calls.add('media ${command.code}');

  Sound sound = (level: 30, isMuted: false);

  @override
  Future<void> setVolume(int level) async {
    if (fail) throw const SystemActionException('sound_failed');
    sound = (level: level, isMuted: sound.isMuted);
  }

  @override
  Future<void> setMuted(bool isMuted) async =>
      sound = (level: sound.level, isMuted: isMuted);

  @override
  Future<Sound?> readSound() async => sound;

  @override
  Future<void> controlPower(PowerCommand command) async {
    if (fail) throw const SystemActionException('power_failed');
    calls.add(command.name);
  }

  @override
  Future<void> showScreen(bool isFull) async => calls.add('screen $isFull');
}

const port = 3918;

/// Запускає справжню передачу команд із папки server/, але без бази.
/// Дозволені токени та ключі описано в самому файлі сервера.
Future<Process> startServer() async {
  final server = await Process.start(
    'node',
    ['../server/test/helpers/relay-server.ts'],
    environment: {'PORT': '$port'},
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
  late LaunchItems launchItems;
  late RoomConnection pc;
  late RoomConnection remote;

  setUp(() async {
    server = await startServer();
    system = FakeSystemController();
    launchItems = LaunchItems(FakeSecretStore());
    pc = RoomConnection.pc(
      serverUrl: 'http://127.0.0.1:$port',
      deviceKey: 'pc-key',
      systemController: system,
      launchItems: launchItems,
    )..connect();
    remote = RoomConnection.controller(
      serverUrl: 'http://127.0.0.1:$port',
      token: 'owner-token',
    )..connect();
    await waitUntil(remote, () => remote.pcs.any((pc) => pc.isOnline));
  });

  tearDown(() async {
    pc.dispose();
    remote.dispose();
    server.kill();
    await server.exitCode;
  });

  test('команди проходять через сервер до ПК, а результат назад', () async {
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const SlidesAction(SlideCommand.next));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    await remote.sendAction(
      id,
      OpenUrlAction.tryCreate('https://example.com')!,
    );
    await waitUntil(pc, () => system.calls.length == 2);
    expect(system.calls, ['next', 'url https://example.com']);
  });

  test('зайвий шлях в адресі сервера не заважає підключитися', () async {
    final other = RoomConnection.controller(
      serverUrl: 'http://127.0.0.1:$port/health',
      token: 'owner-token',
    )..connect();
    addTearDown(other.dispose);
    await waitUntil(other, () => other.isOnline && other.pcs.isNotEmpty);
    expect(other.pcs, hasLength(1));
  });

  test('недійсний токен або ключ пояснюється українською', () async {
    final badRemote = RoomConnection.controller(
      serverUrl: 'http://127.0.0.1:$port',
      token: 'unknown',
    )..connect();
    addTearDown(badRemote.dispose);
    final badPc = RoomConnection.pc(
      serverUrl: 'http://127.0.0.1:$port',
      deviceKey: 'unknown',
      systemController: system,
      launchItems: launchItems,
    )..connect();
    addTearDown(badPc.dispose);
    await waitUntil(badRemote, () => badRemote.message.contains('не діє'));
    await waitUntil(badPc, () => badPc.message.contains('не діє'));
    expect(badRemote.message, contains('увійдіть знову'));
    expect(badPc.message, contains('Підключіть його знову'));
    expect(badRemote.isOnline || badPc.isOnline, isFalse);
  });

  test('після тимчасової помилки сервера підключення повторюється', () async {
    final other = RoomConnection.controller(
      serverUrl: 'http://127.0.0.1:$port',
      token: 'broken-database',
    );
    addTearDown(other.dispose);
    var failures = 0;
    other.addListener(() {
      if (other.message.startsWith('Помилка сервера')) failures++;
    });
    other.connect();
    await waitUntil(other, () => failures >= 2);
  });

  test('вимкнений ПК показується офлайн, а після повернення онлайн', () async {
    pc.dispose();
    await waitUntil(remote, () => !remote.pcs.single.isOnline);
    expect(remote.pcs.single.name, 'ПК');
    expect(remote.pcs.single.lastSeenAt, DateTime.utc(2026, 1, 1, 12));

    pc = RoomConnection.pc(
      serverUrl: 'http://127.0.0.1:$port',
      deviceKey: 'pc-key',
      systemController: system,
      launchItems: launchItems,
    )..connect();
    await waitUntil(remote, () => remote.pcs.single.isOnline);
  });

  test('команда для музики доходить до системи ПК', () async {
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const MediaAction(MediaCommand.playPause));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    expect(system.calls, ['media play_pause']);
  });

  test('пульт бачить гучність ПК одразу та після кожної зміни', () async {
    Future<void> waitForSound(int level, {required bool isMuted}) => waitUntil(
      remote,
      () => remote.pcs.single.sound == (level: level, isMuted: isMuted),
    );

    await waitForSound(30, isMuted: false);
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const VolumeAction(75));
    await waitForSound(75, isMuted: false);
    await remote.sendAction(id, const MuteAction(true));
    await waitForSound(75, isMuted: true);

    system.fail = true;
    await remote.sendAction(id, const VolumeAction(10));
    await waitUntil(remote, () => remote.message.contains('гучність'));
    expect(remote.pcs.single.sound, (level: 75, isMuted: true));
  });

  test('ПК відповідає пульту раніше, ніж засинає', () async {
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const PowerAction(PowerCommand.sleep));
    await waitUntil(remote, () => remote.message == 'ПК прийняв команду');
    expect(system.calls, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(system.calls, ['sleep']);
  });

  test('блокування виконується одразу', () async {
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const PowerAction(PowerCommand.lock));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    expect(system.calls, ['lock']);
  });

  test('якщо вимкнутися не вдалося, ПК показує помилку', () async {
    system.fail = true;
    final id = remote.pcs.single.deviceId;
    await remote.sendAction(id, const PowerAction(PowerCommand.shutdown));
    await waitUntil(pc, () => pc.message.contains('не зміг'));
  });

  test('пульт відкриває лише те, що є у списку ПК', () async {
    const path = r'C:\Docs\Захист.pptx';
    expect(await launchItems.add(LaunchKind.file, path), isNull);
    await waitUntil(remote, () => remote.pcs.single.items.isNotEmpty);
    final deviceId = remote.pcs.single.deviceId;
    final item = remote.pcs.single.items.single;
    expect((item.kind, item.name), (LaunchKind.file, 'Захист'));
    await remote.sendAction(deviceId, LaunchAction(LaunchKind.file, item.id));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    expect(system.calls, ['file $path']);

    // Файл не можна запустити під виглядом програми.
    await remote.sendAction(deviceId, LaunchAction(LaunchKind.app, item.id));
    await waitUntil(remote, () => remote.message.contains('вже немає'));

    await launchItems.remove(item.id);
    await waitUntil(remote, () => remote.pcs.single.items.isEmpty);
    remote.message = '';
    await remote.sendAction(deviceId, LaunchAction(LaunchKind.file, item.id));
    await waitUntil(remote, () => remote.message.contains('вже немає'));
    expect(system.calls, hasLength(1));
  });

  test('віджет з\'являється, а сайт його ховає', () async {
    final id = remote.pcs.single.deviceId;
    const show = ShowWidgetAction(ScreenWidget.defaultClock);
    await remote.sendAction(id, show);
    await waitUntil(pc, () => pc.shownWidget != null);
    expect(pc.shownWidget!.toJson(), ScreenWidget.defaultClock.toJson());

    final site = OpenUrlAction.tryCreate('https://example.com')!;
    await remote.sendAction(id, site);
    await waitUntil(pc, () => pc.shownWidget == null);
    // Команда «сховати», коли нічого не показано, нічого не змінює.
    remote.message = '';
    await remote.sendAction(id, const ShowWidgetAction(null));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    expect(system.calls, [
      'screen true',
      'screen false',
      'url https://example.com',
    ]);
  });

  test('кімната з\'являється на екрані й зникає, коли її закрито', () async {
    final id = remote.pcs.single.deviceId;
    Future<void> sendRoom(Object? session) => http.post(
      Uri.parse('http://127.0.0.1:$port/screen'),
      body: jsonEncode({'session': session}),
    );
    // Без відкритої кімнати показувати нічого.
    await remote.sendAction(id, const ShowSessionAction());
    await waitUntil(remote, () => remote.message.contains('немає відкритої'));
    expect(pc.isRoomShown, isFalse);

    await sendRoom({
      'activity': 'quiz',
      'code': '012345',
      'quizName': 'Розминка',
      'phase': 'lobby',
      'people': <Object>[],
      'question': null,
      'top': <Object>[],
    });
    await waitUntil(pc, () => pc.screenRoom != null);
    await remote.sendAction(id, const ShowSessionAction());
    await waitUntil(pc, () => pc.isRoomShown);
    await sendRoom(null);
    await waitUntil(pc, () => !pc.isRoomShown);
    expect(system.calls, ['screen true', 'screen false']);
  });

  test('фото береться лише зі списку самого пристрою', () async {
    await launchItems.add(LaunchKind.file, r'C:\Docs\Море.JPG');
    await launchItems.add(LaunchKind.file, r'C:\Docs\Захист.pptx');
    await waitUntil(remote, () => remote.pcs.single.items.length == 2);
    final items = remote.pcs.single.items;
    final photo = items.singleWhere((item) => item.isPhoto);
    final document = items.singleWhere((item) => !item.isPhoto);
    expect(photo.name, 'Море');

    final id = remote.pcs.single.deviceId;
    ShowWidgetAction show(String fileId) => ShowWidgetAction(
      PhotoWidget(fileId: fileId, background: 0, size: WidgetSize.large),
    );
    await remote.sendAction(id, show(document.id));
    await waitUntil(remote, () => remote.message.contains('вже немає'));
    expect(pc.shownWidget, isNull);
    await remote.sendAction(id, show(photo.id));
    await waitUntil(remote, () => remote.message == 'ПК виконав команду');
    expect(pc.shownPhotoPath, r'C:\Docs\Море.JPG');
  });

  test('ПК дізнається свою назву з бази', () async {
    final name = Completer<String>();
    pc.dispose();
    pc = RoomConnection.pc(
      serverUrl: 'http://127.0.0.1:$port',
      deviceKey: 'pc-key',
      systemController: system,
      launchItems: launchItems,
      onNameChanged: name.complete,
    )..connect();
    expect(await name.future.timeout(const Duration(seconds: 15)), 'ПК');
  });

  test('видалений ПК просить підключити його знову', () async {
    await http.post(Uri.parse('http://127.0.0.1:$port/remove-pc'));
    await waitUntil(pc, () => !pc.isOnline);
    expect(pc.message, contains('Підключіть його знову'));
  });

  test('пульт отримує запуск шаблону, а після розриву забуває', () async {
    await http.post(
      Uri.parse('http://127.0.0.1:$port/run'),
      body: jsonEncode({
        'id': 'r1',
        'templateId': 't1',
        'state': 'running',
        'startedAt': '2026-12-18T10:00:00.000Z',
        'steps': <Object>[],
      }),
    );
    await waitUntil(remote, () => remote.runs['t1']?.isRunning ?? false);
    server.kill();
    await waitUntil(remote, () => !remote.isOnline);
    expect(remote.runs, isEmpty);
    // Без зв'язку запуск не відкладається на потім.
    expect(await remote.runTemplate('t1'), 'server_unavailable');
  });

  group('команди в обхід сервера', () {
    /// Надсилає ПК команду напряму, щоб перевірити саме його захист.
    Future<void> send(String commandId, Duration timeLeft) => http.post(
      Uri.parse('http://127.0.0.1:$port/send'),
      body: jsonEncode({
        'commandId': commandId,
        'action': {'type': 'slides', 'command': 'next'},
        'expiresAt': DateTime.now().add(timeLeft).millisecondsSinceEpoch,
      }),
    );

    test('повторна команда виконується один раз', () async {
      await send('same-id', const Duration(seconds: 5));
      await send('same-id', const Duration(seconds: 5));
      await send('other-id', const Duration(seconds: 5));
      await waitUntil(pc, () => system.calls.length >= 2);
      expect(system.calls, ['next', 'next']);
    });

    test('прострочена команда не виконується', () async {
      await send('late-id', const Duration(seconds: -1));
      await waitUntil(pc, () => pc.message.contains('запізнилася'));
      expect(system.calls, isEmpty);
    });
  });

  test('чужий пульт не бачить цей ПК', () async {
    final stranger = RoomConnection.controller(
      serverUrl: 'http://127.0.0.1:$port',
      token: 'foreign-token',
    )..connect();
    addTearDown(stranger.dispose);
    await waitUntil(stranger, () => stranger.isOnline);
    await stranger.sendAction(
      remote.pcs.single.deviceId,
      const SlidesAction(SlideCommand.next),
    );
    expect(stranger.pcs, isEmpty);
    expect(stranger.message, 'Помилка: ПК не підключений');
    expect(system.calls, isEmpty);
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
    await remote.sendAction(id, const SlidesAction(SlideCommand.next));
    expect(remote.message, "Немає з'єднання");

    server = await startServer();
    await waitUntil(remote, () => remote.pcs.any((pc) => pc.isOnline));
    await remote.sendAction(
      remote.pcs.single.deviceId,
      const SlidesAction(SlideCommand.previous),
    );
    await waitUntil(pc, () => system.calls.isNotEmpty);
    expect(system.calls, ['previous']);
  });
}
