import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/board.dart';
import 'package:kimnata/hosted_room.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/screen_room.dart';
import 'package:kimnata/screens/activities_screen.dart';
import 'package:kimnata/screens/big_screen_view.dart';
import 'package:kimnata/screens/board_canvas.dart';
import 'package:kimnata/screens/drawing_results_screen.dart';
import 'package:kimnata/screens/host_screen.dart';
import 'package:kimnata/session_summary.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

const session = (
  serverUrl: 'http://pc:3000',
  token: 'token',
  email: 'me@example.com',
);

Map<String, Object?> player(
  String name, {
  int score = 0,
  int place = 1,
  bool isDrawer = false,
  bool hasGuessed = false,
}) => {
  'name': name,
  'score': score,
  'place': place,
  'online': true,
  'hasAnswered': hasGuessed,
  'isDrawer': isDrawer,
};

Map<String, Object?> round({String? word, bool isRunning = true}) => {
  'index': 0,
  'total': 3,
  'drawer': 'Оля',
  'timer': isRunning ? {'remainingMs': 80000, 'paused': false} : null,
  'word': word,
  'guessedCount': 1,
};

Map<String, Object?> hosted(String phase, {Object? round}) => {
  'activity': 'drawing',
  'id': 's1',
  'code': '012345',
  'phase': phase,
  'participants': [
    player('Іван', score: 75, hasGuessed: true),
    player('Оля', score: 25, place: 2, isDrawer: phase == 'drawing'),
    player('Петро', place: 3),
  ],
  'round': round,
};

Map<String, Object?> screen(String phase, {Object? round}) => {
  'activity': 'drawing',
  'code': '012345',
  'phase': phase,
  'people': [
    {'name': 'Оля', 'hasAnswered': false},
    {'name': 'Іван', 'hasAnswered': true},
  ],
  'round': round,
  'top': [
    {'name': 'Іван', 'score': 75, 'place': 1},
  ],
};

void main() {
  test('гру розуміють і ведучий, і великий екран', () {
    final room = HostedRoom.tryParse(hosted('drawing', round: round()));
    expect(room, isA<HostedDrawing>());
    room as HostedDrawing;
    expect(room.title, 'Вгадай малюнок');
    expect(room.round?.drawer, 'Оля');
    expect(room.round?.word, isNull);
    expect(room.participants[1].isDrawer, isTrue);
    expect(HostedRoom.tryParse(hosted('unknown')), isNull);

    final big = ScreenRoom.tryParse(
      screen('reveal', round: round(word: 'кіт')),
    );
    expect(big, isA<ScreenDrawing>());
    expect((big! as ScreenDrawing).round?.word, 'кіт');
  });

  testWidgets('гра відкривається з вибору активності з двома колами', (
    tester,
  ) async {
    final server = FakeServer();
    final connection = FakeConnection();
    server.reply = (_) => FakeServer.json(201, {'id': 's1'});
    connection.showRoom(hosted('lobby'));
    await tester.pumpWidget(
      MaterialApp(
        home: ActivitiesScreen(
          api: server.api,
          session: session,
          connection: connection,
        ),
      ),
    );
    await tester.tap(find.text('Вгадай малюнок'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Двічі'));
    await tester.pumpAndSettle();
    expect(jsonDecode(server.requests.single.body), {
      'activity': 'drawing',
      'laps': 2,
    });
    expect(find.text('Почати гру'), findsOneWidget);
  });

  group('ведучий у грі', () {
    late FakeConnection connection;
    setUp(() => connection = FakeConnection());

    Future<void> open(WidgetTester tester, Map<String, Object?> room) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      connection.showRoom(room);
      await tester.pumpWidget(
        MaterialApp(
          home: HostScreen(
            api: FakeServer().api,
            session: session,
            connection: connection,
          ),
        ),
      );
    }

    testWidgets('почати можна, коли є двоє', (tester) async {
      await open(tester, {
        ...hosted('lobby'),
        'participants': [player('Оля')],
      });
      final start = find.widgetWithText(FilledButton, 'Почати гру');
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(find.text('Потрібно щонайменше двоє учасників.'), findsOneWidget);

      connection.showRoom(hosted('lobby'));
      await tester.pump();
      await tester.tap(start);
      expect(connection.calls, ['next s1']);
    });

    testWidgets('під час раунду слова немає, а керування працює', (
      tester,
    ) async {
      await open(tester, hosted('drawing', round: round()));
      expect(find.text('Раунд 1 з 3. Малює Оля'), findsOneWidget);
      expect(find.text('Вгадали: 1 з 2'), findsOneWidget);
      expect(find.byType(BoardCanvas), findsOneWidget);
      expect(find.textContaining('Слово'), findsNothing);

      await tester.tap(find.text('Пауза'));
      await tester.tap(find.text('+15 с'));
      await tester.tap(find.text('Завершити раунд'));
      expect(connection.calls, ['pause s1', 'extend s1', 'reveal s1']);
    });

    testWidgets('після раунду видно слово й кнопку наступного', (tester) async {
      await open(
        tester,
        hosted('reveal', round: round(word: 'кіт', isRunning: false)),
      );
      expect(find.text('Слово: кіт. Вгадали: 1'), findsOneWidget);
      expect(find.text('1. Іван'), findsOneWidget);
      await tester.tap(find.text('Наступний раунд'));
      expect(connection.calls, ['next s1']);
    });

    testWidgets('у фіналі рейтинг і закриття без питання', (tester) async {
      await open(tester, hosted('finished'));
      expect(find.text('Гру завершено'), findsOneWidget);
      expect(find.text('3. Петро'), findsOneWidget);
      await tester.tap(find.text('Закрити'));
      await tester.pump();
      expect(connection.calls, ['close s1']);
    });
  });

  testWidgets('великий екран: хто малює, а слово лише після раунду', (
    tester,
  ) async {
    final board = Board();
    addTearDown(board.dispose);

    Future<void> show(Map<String, Object?> room, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: BigScreenView(
            room: ScreenRoom.tryParse(room)!,
            serverUrl: 'http://192.168.0.10:3000',
            board: board,
          ),
        ),
      );
    }

    addTearDown(tester.view.reset);
    for (final size in const [Size(1920, 1080), Size(360, 800)]) {
      await show(screen('lobby'), size);
      expect(find.byType(QrCodeView), findsOneWidget);

      await show(screen('drawing', round: round()), size);
      expect(find.byType(BoardCanvas), findsOneWidget);
      expect(find.text('Малює Оля. Вгадали: 1'), findsOneWidget);
      expect(find.text('Код 012 345'), findsOneWidget);

      await show(
        screen('reveal', round: round(word: 'кіт', isRunning: false)),
        size,
      );
      expect(find.text('Це було слово: кіт'), findsOneWidget);

      await show(screen('finished'), size);
      expect(find.text('Переможці'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('минула гра показує рейтинг і слова', (tester) async {
    final server = FakeServer();
    server.reply = (_) => FakeServer.json(200, {
      'participants': [
        {'name': 'Іван', 'score': 75, 'place': 1},
      ],
      'rounds': [
        {'drawer': 'Оля', 'word': 'кіт', 'guessedCount': 1},
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingResultsScreen(
          api: server.api,
          session: session,
          sessionId: 's1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(server.requests.single.url.path, '/sessions/s1/drawing');
    expect(find.text('1. Іван'), findsOneWidget);
    expect(find.text('кіт'), findsOneWidget);
    expect(find.text('Малює: Оля'), findsOneWidget);
    expect(
      parsePastSession({
        'id': 's1',
        'activity': 'drawing',
        'name': 'Вгадай малюнок',
        'createdAt': '2026-12-24T10:00:00Z',
        'participantCount': 3,
      })?.activity,
      'drawing',
    );
  });
}
