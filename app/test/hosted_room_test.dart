import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/hosted_room.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/screens/host_screen.dart';
import 'package:kimnata/screens/quizzes_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'quiz_test.dart' show saved;
import 'template_run_test.dart' show FakeConnection;

Map<String, Object> participant(
  String name, {
  int score = 0,
  int place = 1,
  bool online = true,
  bool hasAnswered = false,
}) => {
  'name': name,
  'score': score,
  'place': place,
  'online': online,
  'hasAnswered': hasAnswered,
};

Map<String, Object?> question({Object? timer, int index = 0}) => {
  'index': index,
  'total': 2,
  'text': 'Столиця Франції?',
  'options': ['Ліон', 'Париж'],
  'correctOption': 1,
  'explanation': 'Париж стоїть на Сені.',
  'counts': [0, 1],
  'timer': timer,
};

Map<String, Object?> room(
  String phase, {
  List<Object> participants = const [],
  Object? question,
}) => {
  'activity': 'quiz',
  'id': 's1',
  'code': '012345',
  'quizName': 'Розминка',
  'phase': phase,
  'participants': participants,
  'question': question,
};

void main() {
  late FakeConnection connection;
  late FakeServer server;
  setUp(() {
    connection = FakeConnection();
    server = FakeServer();
  });

  void setSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> openHost(WidgetTester tester) async {
    setSize(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: HostScreen(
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
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  test('незрозумілий стан кімнати відкидається', () {
    expect(HostedRoom.tryParse(null), isNull);
    expect(HostedRoom.tryParse(room('unknown')), isNull);
    expect(
      HostedQuestion.tryParse({
        ...question(),
        'counts': [1],
      }),
      isNull,
    );
  });

  test('на паузі відлік не йде', () {
    final paused = RoomTimer.tryParse({'remainingMs': 4200, 'paused': true})!;
    expect(paused.secondsLeft, 5);
    expect(HostedQuestion.tryParse(question())!.timer, isNull);
  });

  testWidgets('кімната відкривається з вибраними налаштуваннями', (
    tester,
  ) async {
    setSize(tester);
    server.reply = (request) => request.method == 'GET'
        ? FakeServer.json(200, {
            'quizzes': [saved],
          })
        : FakeServer.json(201, {'id': 's1'});
    await tester.pumpWidget(
      MaterialApp(
        home: QuizzesScreen(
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
    await tap(tester, find.byTooltip('Провести'));
    await tap(tester, find.text('20 с'));
    await tap(tester, find.text('30 с').last);
    await tap(tester, find.text('Перемішати варіанти'));
    await tap(tester, find.text('Імена в рейтингу'));
    connection.showRoom(room('lobby'));
    await tap(tester, find.text('Відкрити кімнату'));
    expect(server.requests.last.url.path, '/sessions');
    expect(jsonDecode(server.requests.last.body), {
      'activity': 'quiz',
      'quizId': 'q1',
      'questionCount': 2,
      'secondsPerQuestion': 30,
      'shuffleQuestions': false,
      'shuffleOptions': true,
      'showNames': false,
    });
    expect(find.text('012 345'), findsOneWidget);
  });

  testWidgets('QR веде на сторінку входу, а почати можна лише з учасниками', (
    tester,
  ) async {
    connection.showRoom(room('lobby'));
    await openHost(tester);
    expect(
      tester.widget<QrCodeView>(find.byType(QrCodeView)).text,
      'http://pc:3000/?code=012345',
    );
    await tap(tester, find.text('Почати вікторину'));
    expect(connection.calls, isEmpty);
    connection.showRoom(room('lobby', participants: [participant('Оля')]));
    await tester.pump();
    expect(find.text('Оля'), findsOneWidget);
    await tap(tester, find.text('Почати вікторину'));
    expect(connection.calls, ['next s1']);
  });

  testWidgets('питання: пауза, час і прихована правильна відповідь', (
    tester,
  ) async {
    final participants = [
      participant('Оля', hasAnswered: true),
      participant('Іван', online: false),
    ];
    connection.showRoom(
      room(
        'question',
        participants: participants,
        question: question(timer: {'remainingMs': 9000, 'paused': true}),
      ),
    );
    await openHost(tester);
    expect(find.text('Відповіли: 1 з 2'), findsOneWidget);
    expect(find.text('Пауза, 9 с'), findsOneWidget);
    expect(find.text("без відповіді, немає зв'язку"), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(find.text('Париж стоїть на Сені.'), findsNothing);
    await tap(tester, find.text('Продовжити'));
    await tap(tester, find.text('+15 с'));
    await tap(tester, find.text('Завершити питання'));
    expect(connection.calls, ['resume s1', 'extend s1', 'reveal s1']);

    connection.showRoom(
      room('reveal', participants: participants, question: question(index: 1)),
    );
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text('Париж стоїть на Сені.'), findsOneWidget);
    expect(find.text('Показати підсумок'), findsOneWidget);
  });

  testWidgets('великий екран показуємо на вибраному пристрої', (tester) async {
    connection.showRoom(room('lobby'));
    await openHost(tester);
    await tap(tester, find.text('Показати на екрані'));
    expect(find.textContaining('Немає пристроїв онлайн'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    RemotePc device(String id, {required bool isOnline}) => (
      deviceId: id,
      name: 'Пристрій $id',
      isScreenOnly: false,
      isOnline: isOnline,
      lastSeenAt: null,
      sound: null,
      items: const [],
    );
    connection.pcs = [
      device('1', isOnline: true),
      device('2', isOnline: false),
    ];
    await tap(tester, find.text('Показати на екрані'));
    expect(find.text('Пристрій 2'), findsNothing);
    await tap(tester, find.text('Пристрій 1'));
    await tap(tester, find.text('Показати на екрані'));
    await tap(tester, find.byTooltip('Прибрати з екрана'));
    expect(connection.calls, ['show_session 1', 'show_widget 1']);
  });

  testWidgets('відмову сервера й розрив видно, а кімната не зникає', (
    tester,
  ) async {
    connection.showRoom(room('lobby', participants: [participant('Оля')]));
    await openHost(tester);
    connection.error = 'wrong_phase';
    await tap(tester, find.text('Почати вікторину'));
    expect(find.text('Помилка: зараз цього зробити не можна'), findsOneWidget);
    connection.lose();
    await tester.pump();
    expect(find.text("З'єднання втрачено"), findsOneWidget);
    expect(find.text('012 345'), findsOneWidget);
  });

  testWidgets('закриття посеред гри питає, а після підсумку ні', (
    tester,
  ) async {
    connection.showRoom(room('question', question: question()));
    await openHost(tester);
    await tap(tester, find.text('Закрити'));
    expect(connection.calls, isEmpty);
    await tap(tester, find.text('Закрити кімнату'));
    expect(connection.calls, ['close s1']);

    connection.showRoom(
      room(
        'finished',
        participants: [
          participant('Оля', score: 900),
          participant('Іван', score: 500, place: 2),
        ],
      ),
    );
    await tester.pump();
    expect(find.text('2. Іван'), findsOneWidget);
    await tap(tester, find.text('Закрити'));
    expect(connection.calls, ['close s1', 'close s1']);
    connection.showRoom(null);
    await tester.pump();
    expect(find.text('Кімнату закрито'), findsOneWidget);
  });
}
