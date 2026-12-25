import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/screens/home_screen.dart';
import 'package:kimnata/screens/room_view.dart';
import 'package:kimnata/template.dart';
import 'package:kimnata/template_run.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection, run;

Map<String, Object> template(String id, String name, String scene) => {
  'id': id,
  'name': name,
  'offlinePolicy': 'skip',
  'scene': scene,
  'actions': <Object>[],
};

void main() {
  late FakeServer server;
  late FakeConnection connection;

  setUp(() {
    connection = FakeConnection()
      ..pcs = [
        (
          deviceId: 'pc1',
          name: 'Ноутбук',
          isScreenOnly: false,
          isOnline: true,
          lastSeenAt: null,
          sound: null,
          items: const [],
        ),
        (
          deviceId: 'tab',
          name: 'Планшет',
          isScreenOnly: true,
          isOnline: false,
          lastSeenAt: null,
          sound: null,
          items: const [],
        ),
      ];
    server = FakeServer()
      ..reply = (request) => request.url.path.endsWith('/runs')
          ? FakeServer.json(200, {'runs': <Object>[]})
          : FakeServer.json(200, {
              'templates': [
                template('t1', 'Вечір', 'cinema'),
                template('t2', 'Сон', 'night'),
              ],
            });
  });

  Future<void> open(WidgetTester tester, {double width = 360}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          api: server.api,
          session: const (
            serverUrl: 'http://pc:3000',
            token: 'token',
            email: 'me@example.com',
          ),
          onLogout: () => fail('вихід з облікового запису не потрібен'),
          onChangeServer: (_) async {},
          connect: (_) => connection,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  RoomView room(WidgetTester tester) => tester.widget(find.byType(RoomView));

  testWidgets('до відкритої кімнати можна повернутися', (tester) async {
    await open(tester);
    expect(find.text('Повернутися до кімнати'), findsNothing);
    expect(find.text('Покликати гостей'), findsOneWidget);
    connection.showRoom({
      'activity': 'quiz',
      'id': 's1',
      'code': '012345',
      'quizName': 'Розминка',
      'phase': 'lobby',
      'participants': <Object>[],
      'question': null,
    });
    await tester.pump();
    expect(find.text('Покликати гостей'), findsNothing);
    await tap(tester, find.text('Повернутися до кімнати'));
    expect(find.text('012 345'), findsOneWidget);
  });

  testWidgets('вибраний шаблон змінює кімнату, а запуск окремо', (
    tester,
  ) async {
    await open(tester);
    expect(room(tester).scene, RoomScene.day);
    expect((room(tester).hasPc, room(tester).hasScreen), (true, false));
    expect(find.text('Пристрої онлайн: 1 з 2'), findsOneWidget);

    await tap(tester, find.text('Вечір'));
    expect(room(tester).scene, RoomScene.cinema);
    // Випадкове натискання на кружок нічого не запускає.
    expect(connection.calls, isEmpty);
    await tap(tester, find.text('Вечір'));
    expect(room(tester).scene, RoomScene.day);

    await tap(tester, find.text('Сон'));
    await tap(tester, find.text('Запустити «Сон»'));
    expect(connection.calls, ['run t2']);
  });

  testWidgets('кімната показує шаблон, який виконується', (tester) async {
    await open(tester);
    connection.show({...run('r1', 'running', []), 'templateId': 't2'});
    await tester.pumpAndSettle();
    expect(room(tester).scene, RoomScene.night);
    expect(connection.runs['t2']!.state, RunState.running);
  });

  Future<void> openRemote(WidgetTester tester) async {
    await open(tester);
    await tap(tester, find.text('Пульт'));
    expect(find.text('Адреса сайту'), findsOneWidget);
    // «Вийти» закриває обліковий запис, тому в пульті його немає.
    expect(find.text('Вийти'), findsNothing);
  }

  void expectMenu() {
    expect(find.text('Шаблони'), findsOneWidget);
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.byType(RoomView), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
  }

  testWidgets('стрілка «назад» повертає з пульта в меню', (tester) async {
    await openRemote(tester);
    expect(find.text('Ноутбук'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Планшет'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, find.byType(BackButton));
    expectMenu();
  });

  testWidgets('системна кнопка «назад» не закриває застосунок', (tester) async {
    await openRemote(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expectMenu();
  });

  testWidgets('кожен вигляд кімнати малюється без помилок', (tester) async {
    for (final scene in RoomScene.values) {
      for (final isOn in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: RoomView(scene: scene, hasPc: isOn, hasScreen: isOn),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('головний екран вміщується на планшеті', (tester) async {
    await open(tester, width: 1200);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(RoomView)).width, 560);
  });
}
