import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/hosted_room.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/screens/templates_screen.dart';
import 'package:kimnata/template_run.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

/// З'єднання без мережі: запам'ятовує запити, а стан змінює тест.
class FakeConnection extends RoomConnection {
  FakeConnection()
    : super.controller(serverUrl: 'http://pc:3000', token: 'token') {
    isOnline = true;
  }

  final calls = <String>[];
  String? error;

  @override
  Future<String?> runTemplate(String id) async {
    calls.add('run $id');
    return error;
  }

  @override
  Future<String?> stopTemplate(String id) async {
    calls.add('stop $id');
    return error;
  }

  @override
  Future<String?> controlRoom(String id, RoomCommand command) async {
    calls.add('${command.name} $id');
    return error;
  }

  @override
  Future<String?> startPoll(
    String id,
    String text,
    List<String> options,
  ) async {
    calls.add('poll $id $text ${options.join('/')}');
    return error;
  }

  @override
  Future<String?> removeWord(String id, String text) async {
    calls.add('remove $id $text');
    return error;
  }

  @override
  Future<void> sendAction(String deviceId, DeviceAction action) async =>
      calls.add('${action.toJson()['type']} $deviceId');

  /// Так само сервер надсилає стан кімнати.
  void showRoom(Map<String, Object?>? json) {
    hostedRoom = HostedRoom.tryParse(json);
    notifyListeners();
  }

  void show(Map<String, Object> json) {
    final run = TemplateRun.tryParse(json)!;
    runs[run.templateId] = run;
    notifyListeners();
  }

  void lose() {
    isOnline = false;
    runs.clear();
    message = "З'єднання втрачено";
    notifyListeners();
  }
}

Map<String, Object> step(String state, {String? error, Object? action}) => {
  'deviceId': 'pc1',
  'deviceName': 'Ноутбук',
  'delaySeconds': 5,
  'action': action ?? {'type': 'mute', 'muted': true},
  'state': state,
  'error': ?error,
};

Map<String, Object> run(String id, String state, List<Object> steps) => {
  'id': id,
  'templateId': 't1',
  'state': state,
  'startedAt': '2026-12-18T10:00:00.000Z',
  'steps': steps,
};

void main() {
  late FakeServer server;
  late FakeConnection connection;
  late List<Object> journal;

  setUp(() {
    server = FakeServer();
    connection = FakeConnection();
    journal = [];
  });

  /// Відкриває список із одним шаблоном, який виконує [action].
  Future<void> open(WidgetTester tester, {Object? action}) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.reply = (request) => request.url.path.endsWith('/runs')
        ? FakeServer.json(200, {'runs': journal})
        : FakeServer.json(200, {
            'templates': [
              {
                'id': 't1',
                'name': 'Захист',
                'offlinePolicy': 'skip',
                'actions': [
                  {
                    'deviceId': 'pc1',
                    'delaySeconds': 5,
                    'action': action ?? {'type': 'mute', 'muted': true},
                  },
                ],
              },
            ],
          });
    await tester.pumpWidget(
      MaterialApp(
        home: TemplatesScreen(
          api: server.api,
          session: const (
            serverUrl: 'http://pc:3000',
            token: 'token',
            email: 'me@example.com',
          ),
          connection: connection,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  int journalRequests() =>
      server.requests.where((r) => r.url.path == '/templates/t1/runs').length;

  test('запуск із невідомим станом не показуємо', () {
    expect(TemplateRun.tryParse(run('r1', 'paused', [])), isNull);
    expect(TemplateRun.tryParse(run('r1', 'running', [step('lost')])), isNull);
    expect(
      TemplateRun.tryParse(run('r1', 'running', [step('done')])),
      isNotNull,
    );
  });

  testWidgets('кнопка запускає шаблон, а екран показує перебіг', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byTooltip('Запустити'));
    expect(connection.calls, ['run t1']);

    connection.show(run('r1', 'running', [step('delay'), step('pending')]));
    await tester.pumpAndSettle();
    expect(find.text('Виконується'), findsOneWidget);
    expect(find.text('Ноутбук: пауза 5 с'), findsOneWidget);
    expect(find.text('Ноутбук: чекає черги'), findsOneWidget);
    expect(find.text('Запустити'), findsNothing);

    await tap(tester, find.text('Зупинити'));
    expect(connection.calls, ['run t1', 'stop t1']);

    final result = run('r1', 'stopped', [step('done'), step('skipped')]);
    journal = [result];
    connection.show(result);
    await tester.pumpAndSettle();
    // Запуск є і в журналі, і в події, але на екрані він один.
    expect(find.text('Зупинено'), findsOneWidget);
    expect(find.text('Запустити'), findsOneWidget);
  });

  testWidgets('сон і вимкнення потребують підтвердження', (tester) async {
    await open(tester, action: {'type': 'power', 'command': 'shutdown'});
    await tap(tester, find.byTooltip('Запустити'));
    expect(find.textContaining('присипляє або вимикає ПК'), findsOneWidget);
    await tap(tester, find.text('Скасувати'));
    expect(connection.calls, isEmpty);
    await tap(tester, find.text('Запустити'));
    await tap(tester, find.text('Запустити').last);
    expect(connection.calls, ['run t1']);
  });

  testWidgets('блокування підтвердження не потребує', (tester) async {
    await open(tester, action: {'type': 'power', 'command': 'lock'});
    await tap(tester, find.byTooltip('Запустити'));
    expect(connection.calls, ['run t1']);
  });

  testWidgets('журнал показує причини помилок', (tester) async {
    journal = [
      run('r3', 'finished', [
        step('done'),
        step('failed', error: 'sound_failed'),
        step('skipped', error: 'device_offline'),
      ]),
      {...run('r2', 'cancelled', []), 'scheduled': true},
      run('r1', 'interrupted', []),
    ];
    await open(tester);
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Журнал'));
    expect(connection.calls, isEmpty);
    expect(find.text('Виконано 1 з 3'), findsOneWidget);
    expect(
      find.text('Ноутбук: помилка: не вдалося змінити гучність'),
      findsOneWidget,
    );
    expect(find.text('Ноутбук: пропущено: ПК не підключений'), findsOneWidget);
    expect(find.textContaining('Скасовано'), findsOneWidget);
    expect(find.textContaining('Перервано'), findsOneWidget);
    expect(find.textContaining('за розкладом'), findsOneWidget);
  });

  testWidgets('уже запущений шаблон не запускається вдруге', (tester) async {
    connection.show(run('r1', 'running', [step('delay')]));
    await open(tester);
    await tap(tester, find.byTooltip('Запустити'));
    expect(connection.calls, isEmpty);
    expect(find.text('Зупинити'), findsOneWidget);
  });

  testWidgets('після розриву журнал завантажується знову', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Запустити'));
    connection.show(run('r1', 'running', [step('delay')]));
    await tester.pumpAndSettle();

    connection.lose();
    await tester.pumpAndSettle();
    expect(find.text("З'єднання втрачено"), findsOneWidget);

    // Доки зв'язку не було, шаблон завершився без нас.
    journal = [
      run('r1', 'finished', [step('done')]),
    ];
    final before = journalRequests();
    connection
      ..isOnline = true
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(journalRequests(), before + 1);
    expect(find.text('Виконано'), findsOneWidget);
    expect(find.text('Запустити'), findsOneWidget);
  });

  testWidgets('відмову сервера видно на екрані', (tester) async {
    connection.error = 'template_empty';
    await open(tester);
    await tap(tester, find.byTooltip('Запустити'));
    expect(find.textContaining('не лишилося дій'), findsOneWidget);
  });
}
