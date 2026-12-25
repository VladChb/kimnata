import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/board.dart';
import 'package:kimnata/hosted_room.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/screen_room.dart';
import 'package:kimnata/screens/activities_screen.dart';
import 'package:kimnata/screens/big_screen_view.dart';
import 'package:kimnata/screens/host_screen.dart';
import 'package:kimnata/screens/session_history_screen.dart';
import 'package:kimnata/wheel_spin.dart';
import 'package:kimnata/word_cloud.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

const session = (
  serverUrl: 'http://pc:3000',
  token: 'token',
  email: 'me@example.com',
);

const people = [
  {'name': 'Оля', 'online': true, 'hasAnswered': true},
  {'name': 'Іван', 'online': true, 'hasAnswered': false},
];

const cloud = [
  {'text': 'радість', 'count': 3},
  {'text': 'сон', 'count': 1},
];

Map<String, Object?> words({List<Object> words = cloud, bool isOpen = true}) =>
    {
      'activity': 'words',
      'id': 's1',
      'code': '012345',
      'topic': 'Який настрій?',
      'isOpen': isOpen,
      'participants': people,
      'people': people,
      'words': words,
    };

Map<String, Object?> spin(int index, {int winner = 1, int elapsedMs = 0}) => {
  'index': index,
  'items': ['Оля', 'Іван'],
  'winner': winner,
  'elapsedMs': elapsedMs,
};

Map<String, Object?> wheel({
  Object? spin,
  List<String> items = const ['Оля', 'Іван'],
}) => {
  'activity': 'wheel',
  'id': 's1',
  'code': '012345',
  'participants': people,
  'people': people,
  'items': items,
  'spin': spin,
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

  Future<void> openBigScreen(
    WidgetTester tester,
    Map<String, Object?> json,
    Size size,
  ) => open(
    tester,
    BigScreenView(
      room: ScreenRoom.tryParse(json)!,
      serverUrl: 'http://pc:3000',
      board: Board(),
    ),
    size: size,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  test('розмір слова залежить від того, як часто його надсилали', () {
    final words = parseWords(cloud);
    expect(wordWeight(3, words), 1);
    expect(wordWeight(1, words), 0);
    // Усі слова по одному разу: вони однакові, а не найменші.
    expect(wordWeight(1, parseWords([cloud.last])), 0.3);
  });

  test('колесо зупиняється серединою сектора переможця під стрілкою', () {
    for (var winner = 0; winner < 3; winner++) {
      final wheel = WheelSpin(
        index: 0,
        items: const ['а', 'б', 'в'],
        winner: winner,
        elapsedMs: 0,
      );
      final sector = winner * 2 * pi / 3;
      expect(cos(wheel.finalAngle + sector), closeTo(1, 1e-9));
    }
    expect(WheelSpin.tryParse(spin(0, winner: 2)), isNull);
    expect(WheelSpin.tryParse(spin(0, elapsedMs: 9000))!.progress, 1);
  });

  testWidgets('хмара слів і колесо відкриваються з вибору активності', (
    tester,
  ) async {
    server.reply = (_) => FakeServer.json(409, {'error': 'session_active'});
    await open(
      tester,
      ActivitiesScreen(
        api: server.api,
        session: session,
        connection: connection,
      ),
    );
    await tap(tester, find.text('Хмара слів'));
    await tap(tester, find.text('Відкрити кімнату'));
    expect(find.text('Напишіть питання'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Який настрій? ');
    await tap(tester, find.text('Відкрити кімнату'));
    expect(jsonDecode(server.requests.last.body), {
      'activity': 'words',
      'topic': 'Який настрій?',
    });

    await tap(tester, find.text('Колесо вибору'));
    await tester.enterText(find.byType(TextField), 'Чай');
    await tap(tester, find.text('Відкрити кімнату'));
    expect(find.text('Потрібно щонайменше 2 варіанти'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Чай\nчай');
    await tap(tester, find.text('Відкрити кімнату'));
    expect(find.text('Варіанти не мають повторюватися'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Чай\n\n Кава \n');
    await tap(tester, find.text('Відкрити кімнату'));
    expect(jsonDecode(server.requests.last.body), {
      'activity': 'wheel',
      'options': ['Чай', 'Кава'],
    });

    // Порожнє поле: на колесі імена учасників.
    await tap(tester, find.text('Колесо вибору'));
    await tap(tester, find.text('Відкрити кімнату'));
    expect(jsonDecode(server.requests.last.body), {
      'activity': 'wheel',
      'options': <String>[],
    });
  });

  testWidgets('ведучий прибирає слово й завершує збір', (tester) async {
    connection.showRoom(words(words: const []));
    await openHost(tester);
    expect(find.byType(QrCodeView), findsOneWidget);

    connection.showRoom(words());
    await tester.pump();
    expect(find.byType(QrCodeView), findsNothing);
    expect(find.text('відповідь є'), findsOneWidget);
    await tap(tester, find.byTooltip('Прибрати «радість»'));
    await tap(tester, find.text('Завершити збір'));
    expect(connection.calls, ['remove s1 радість', 'reveal s1']);

    connection.error = 'word_not_found';
    await tap(tester, find.byTooltip('Прибрати «сон»'));
    expect(find.textContaining('цього слова вже немає'), findsOneWidget);

    // Без завершення слова зникнуть, тому перепитуємо.
    await tap(tester, find.text('Закрити'));
    expect(find.textContaining('спершу завершіть збір'), findsOneWidget);
    await tap(tester, find.text('Скасувати'));
    connection.showRoom(words(isOpen: false));
    await tester.pump();
    expect(find.text('Завершити збір'), findsNothing);
    await tap(tester, find.text('Закрити'));
    expect(connection.calls.last, 'close s1');
  });

  testWidgets('великий екран: частіше слово більше', (tester) async {
    for (final size in const [Size(1920, 1080), Size(360, 800)]) {
      await openBigScreen(tester, words(words: const []), size);
      expect(find.byType(QrCodeView), findsOneWidget);
      await openBigScreen(tester, words(), size);
      double fontSize(String text) =>
          tester.widget<Text>(find.text(text)).style!.fontSize!;
      expect(fontSize('радість'), greaterThan(fontSize('сон')));
      expect(find.text('Код 012 345'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('ведучий крутить колесо, результат видно після зупинки', (
    tester,
  ) async {
    connection.showRoom(wheel(items: const ['Оля']));
    await openHost(tester);
    await tap(tester, find.text('Крутити'));
    expect(connection.calls, isEmpty);
    expect(find.textContaining('щонайменше двоє'), findsOneWidget);

    connection.showRoom(wheel());
    await tester.pump();
    await tap(tester, find.text('Крутити'));
    expect(connection.calls, ['next s1']);

    connection.showRoom(wheel(spin: spin(0)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Колесо крутиться…'), findsOneWidget);
    expect(find.text('Випало: Іван'), findsNothing);
    // Під час обертання вдруге не крутимо.
    await tester.tap(find.text('Крутити ще раз'));
    expect(connection.calls, hasLength(1));

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Випало: Іван'), findsOneWidget);

    // Хтось зайшов: стан новий, а запуск той самий.
    connection.showRoom(wheel(spin: spin(0, elapsedMs: 6000)));
    await tester.pump();
    expect(find.text('Випало: Іван'), findsOneWidget);
    connection.showRoom(wheel(spin: spin(1, winner: 0)));
    await tester.pump();
    expect(find.text('Колесо крутиться…'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Випало: Оля'), findsOneWidget);
  });

  testWidgets('великий екран крутить колесо без кнопок', (tester) async {
    for (final size in const [Size(1920, 1080), Size(360, 800)]) {
      await openBigScreen(tester, wheel(), size);
      expect(find.byType(QrCodeView), findsOneWidget);
      // Екран підключився, коли колесо вже зупинилося.
      await openBigScreen(tester, wheel(spin: spin(0, elapsedMs: 6000)), size);
      await tester.pumpAndSettle();
      expect(find.text('Випало: Іван'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  test('ведучий бачить учасників біля колеса', () {
    final room = HostedRoom.tryParse(wheel())! as HostedWheel;
    expect(room.participants.map((p) => p.name), ['Оля', 'Іван']);
    expect(HostedRoom.tryParse({...wheel(), 'items': null}), isNull);
  });

  testWidgets('минулу хмару можна переглянути й видалити', (tester) async {
    var isRemoved = false;
    server.reply = (request) {
      if (request.method == 'DELETE') {
        isRemoved = true;
        return FakeServer.json(200, {});
      }
      if (request.url.path == '/sessions/s1/words') {
        return FakeServer.json(200, {'name': 'Який настрій?', 'words': cloud});
      }
      return FakeServer.json(200, {
        'sessions': [
          if (!isRemoved)
            {
              'id': 's1',
              'activity': 'words',
              'name': 'Який настрій?',
              'createdAt': '2026-12-18T12:00:00.000Z',
              'participantCount': 2,
            },
        ],
      });
    };
    await open(tester, SessionHistoryScreen(api: server.api, session: session));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Який настрій?'));
    expect(find.text('радість'), findsOneWidget);
    await tap(tester, find.byType(BackButton));

    await tap(tester, find.byTooltip('Видалити'));
    expect(find.textContaining('зникнуть назавжди'), findsOneWidget);
    await tap(tester, find.text('Скасувати'));
    expect(isRemoved, isFalse);

    await tap(tester, find.byTooltip('Видалити'));
    await tap(tester, find.text('Видалити'));
    expect(isRemoved, isTrue);
    expect(find.text('Який настрій?'), findsNothing);
  });
}
