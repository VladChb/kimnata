import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/board.dart';
import 'package:kimnata/hosted_room.dart';
import 'package:kimnata/poll.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/screen_room.dart';
import 'package:kimnata/screens/activities_screen.dart';
import 'package:kimnata/screens/big_screen_view.dart';
import 'package:kimnata/screens/host_screen.dart';
import 'package:kimnata/screens/session_history_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

const session = (
  serverUrl: 'http://pc:3000',
  token: 'token',
  email: 'me@example.com',
);

Map<String, Object?> poll({List<int>? counts}) => {
  'index': 0,
  'text': 'Що на обід?',
  'options': ['Борщ', 'Піца'],
  'counts': counts,
};

const people = [
  {'name': 'Оля', 'online': true, 'hasAnswered': true},
  {'name': 'Іван', 'online': true, 'hasAnswered': false},
];

Map<String, Object?> room({Object? poll}) => {
  'activity': 'poll',
  'id': 's1',
  'code': '012345',
  'participants': people,
  'poll': poll,
};

void main() {
  late FakeConnection connection;
  late FakeServer server;
  setUp(() {
    connection = FakeConnection();
    server = FakeServer();
  });

  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(360, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pump();
  }

  Future<void> openHost(WidgetTester tester) => open(
    tester,
    HostScreen(api: server.api, session: session, connection: connection),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  test('незрозуміле голосування відкидається', () {
    expect(Poll.tryParse(poll(counts: [1])), isNull);
    expect(Poll.tryParse(poll())!.isOpen, isTrue);
    expect(Poll.tryParse(poll(counts: [1, 2]))!.total, 3);
    expect(HostedRoom.tryParse({...room(), 'activity': 'unknown'}), isNull);
  });

  testWidgets('голосування відкривається з вибору активності', (tester) async {
    server.reply = (_) => FakeServer.json(409, {'error': 'session_active'});
    await open(
      tester,
      ActivitiesScreen(
        api: server.api,
        session: session,
        connection: connection,
      ),
    );
    await tap(tester, find.text('Голосування'));
    expect(find.textContaining('попередня кімната'), findsOneWidget);

    server.reply = (_) => FakeServer.json(201, {'id': 's1'});
    connection.showRoom(room());
    await tap(tester, find.text('Голосування'));
    expect(jsonDecode(server.requests.last.body), {'activity': 'poll'});
    expect(find.byType(QrCodeView), findsOneWidget);
    expect(find.text('012 345'), findsOneWidget);
  });

  testWidgets('форма перевіряє питання й лишається після помилки', (
    tester,
  ) async {
    connection.showRoom(room());
    await openHost(tester);
    await tap(tester, find.text('Поставити питання'));
    final start = find.text('Почати голосування');
    await tap(tester, start);
    expect(find.text('Напишіть питання'), findsOneWidget);

    Future<void> type(String label, String text) =>
        tester.enterText(find.widgetWithText(TextField, label), text);
    await type('Питання', ' Що на обід? ');
    await type('Варіант 1', 'Борщ');
    await type('Варіант 2', 'борщ');
    await tap(tester, start);
    expect(find.text('Варіанти не мають повторюватися'), findsOneWidget);
    await type('Варіант 2', 'Піца');
    await tap(tester, find.text('Додати варіант'));
    expect(connection.calls, isEmpty);

    connection.error = 'wrong_phase';
    await tap(tester, start);
    expect(find.textContaining('цього зробити не можна'), findsOneWidget);
    connection.error = null;
    await tap(tester, start);
    // Порожній третій варіант пропущено.
    expect(connection.calls.last, 'poll s1 Що на обід? Борщ/Піца');
    expect(start, findsNothing);
  });

  testWidgets('ведучий бачить розподіл лише після завершення', (tester) async {
    connection.showRoom(room(poll: poll()));
    await openHost(tester);
    expect(find.text('Проголосували: 1 з 2'), findsOneWidget);
    expect(find.text('відповідь є'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tap(tester, find.text('Завершити голосування'));
    expect(connection.calls, ['reveal s1']);

    connection.showRoom(room(poll: poll(counts: [1, 0])));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
    expect(find.text('Голосів: 1'), findsOneWidget);
    expect(find.text('Нове питання'), findsOneWidget);
  });

  testWidgets('великий екран: рука під час голосування, смуги після', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> show(Object? poll, Size size) => open(
      tester,
      BigScreenView(
        room: ScreenRoom.tryParse({
          'activity': 'poll',
          'code': '012345',
          'people': people,
          'poll': poll,
        })!,
        serverUrl: 'http://pc:3000',
        board: Board(),
      ),
      size: size,
    );
    for (final size in const [Size(1920, 1080), Size(360, 800)]) {
      await show(null, size);
      expect(find.byType(QrCodeView), findsOneWidget);
      await show(poll(), size);
      expect(find.text('Проголосували: 1 з 2'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('відповідь є')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await show(poll(counts: [1, 0]), size);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      expect(find.bySemanticsLabel(RegExp('відповідь є')), findsNothing);
      expect(tester.takeException(), isNull);
    }
    semantics.dispose();
  });

  testWidgets('минуле голосування відкриває результати', (tester) async {
    server.reply = (request) => request.url.path == '/sessions'
        ? FakeServer.json(200, {
            'sessions': [
              {
                'id': 's1',
                'activity': 'poll',
                'name': 'Голосування',
                'createdAt': '2026-12-18T12:00:00.000Z',
                'participantCount': 2,
              },
            ],
          })
        : FakeServer.json(200, {
            'polls': [
              poll(counts: [0, 2]),
            ],
          });
    await open(tester, SessionHistoryScreen(api: server.api, session: session));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Голосування'));
    expect(server.requests.last.url.path, '/sessions/s1/polls');
    expect(find.text('Що на обід?'), findsOneWidget);
    expect(find.text('Голосів: 2'), findsOneWidget);
  });
}
