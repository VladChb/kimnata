import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/board.dart';
import 'package:kimnata/hosted_room.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/screen_room.dart';
import 'package:kimnata/screens/activities_screen.dart';
import 'package:kimnata/screens/big_screen_view.dart';
import 'package:kimnata/screens/board_canvas.dart';
import 'package:kimnata/screens/host_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

const session = (
  serverUrl: 'http://pc:3000',
  token: 'token',
  email: 'me@example.com',
);

Map<String, Object?> stroke(int id, {List<List<int>> points = const []}) => {
  'kind': 'stroke',
  'id': id,
  'color': 1,
  'size': 0,
  'points': points,
};

Map<String, Object?> room() => {
  'activity': 'board',
  'id': 's1',
  'code': '012345',
  'participants': [
    {'name': 'Оля', 'online': true},
    {'name': 'Іван', 'online': false},
  ],
};

/// Запам'ятовує події дошки замість надсилання на сервер.
class _BoardConnection extends FakeConnection {
  @override
  Future<String?> startStroke(int color, int size, Offset point) async {
    calls.add('start $color $size ${point.dx.toInt()},${point.dy.toInt()}');
    return error;
  }

  @override
  Future<String?> addStrokePoints(List<Offset> points) async {
    calls.add('points ${points.length}');
    return error;
  }

  @override
  void endStroke() => calls.add('end');

  @override
  Future<String?> addNote(int color, Offset point, String text) async {
    calls.add('note $color ${point.dx.toInt()},${point.dy.toInt()} $text');
    return error;
  }

  @override
  Future<String?> undoBoard() async {
    calls.add('undo');
    return error;
  }

  @override
  Future<String?> clearBoard() async {
    calls.add('clear');
    return error;
  }
}

void main() {
  test('дошка застосовує знімок і зміни, а неправильне пропускає', () {
    final board = Board();
    var notified = 0;
    board.addListener(() => notified++);
    board.replace({
      'items': [
        stroke(
          1,
          points: [
            [0, 0],
          ],
        ),
        {...stroke(2), 'color': 6},
        {
          'kind': 'note',
          'id': 3,
          'color': 0,
          'point': [5, 5],
          'text': 'Ідея',
        },
        {'kind': 'image', 'id': 4},
      ],
    });
    expect(board.items.map((item) => item.id), [1, 3]);

    board.apply({
      'type': 'points',
      'id': 1,
      'points': [
        [10, 10],
        ['x', 1],
      ],
    });
    expect((board.items.first as BoardStroke).points, const [
      Offset.zero,
      Offset(10, 10),
    ]);
    board.apply({'type': 'add', 'item': stroke(5)});
    board.apply({'type': 'remove', 'id': 3});
    expect(board.items.map((item) => item.id), [1, 5]);
    board.apply({'type': 'unknown'});
    board.apply({'type': 'clear'});
    expect(board.isEmpty, isTrue);
    // Невідома подія нічого не перемальовує.
    expect(notified, 5);
  });

  test('кімнату дошки розуміє і ведучий, і великий екран', () {
    final hosted = HostedRoom.tryParse(room())! as HostedBoard;
    expect(hosted.title, 'Спільна дошка');
    expect(hosted.participants.last, (name: 'Іван', isOnline: false));
    final screen = ScreenRoom.tryParse({
      'activity': 'board',
      'code': '012345',
      'people': [
        {'name': 'Оля', 'hasAnswered': false},
      ],
    });
    expect(screen, isA<ScreenBoard>());
    expect(ScreenRoom.tryParse({'activity': 'board', 'code': '1'}), isNull);
  });

  testWidgets('дошка відкривається з вибору активності', (tester) async {
    final server = FakeServer();
    final connection = FakeConnection();
    server.reply = (_) => FakeServer.json(201, {'id': 's1'});
    connection.showRoom(room());
    await tester.pumpWidget(
      MaterialApp(
        home: ActivitiesScreen(
          api: server.api,
          session: session,
          connection: connection,
        ),
      ),
    );
    await tester.tap(find.text('Спільна дошка'));
    await tester.pumpAndSettle();
    expect(jsonDecode(server.requests.single.body), {'activity': 'board'});
    expect(find.byType(BoardCanvas), findsOneWidget);
  });

  group('ведучий на дошці', () {
    late _BoardConnection connection;
    setUp(() => connection = _BoardConnection()..showRoom(room()));

    Future<void> open(WidgetTester tester) async {
      // Дошка завширшки 800 пікселів: одиниця дошки — пів пікселя.
      tester.view.physicalSize = const Size(824, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: HostScreen(
            api: FakeServer().api,
            session: session,
            connection: connection,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('лінія надсилається частинами в одиницях дошки', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byTooltip('Червоний'));
      await tester.tap(find.byTooltip('Товста'));
      await tester.pump();
      final canvas = tester.getTopLeft(find.byType(BoardCanvas));
      final gesture = await tester.startGesture(canvas + const Offset(50, 25));
      for (var step = 1; step <= 60; step++) {
        await gesture.moveBy(const Offset(5, 0));
      }
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));

      expect(connection.calls.first, 'start 1 2 100,50');
      // 60 точок не вміщуються в одну частину з 50.
      expect(connection.calls.sublist(1), ['points 50', 'points 10', 'end']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('нотатка ставиться в місце натискання', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Нотатка'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), ' План ');
      await tester.tap(find.text('Далі'));
      await tester.pumpAndSettle();
      expect(find.textContaining('поставити нотатку'), findsOneWidget);

      final canvas = tester.getTopLeft(find.byType(BoardCanvas));
      await tester.tapAt(canvas + const Offset(200, 100));
      await tester.pump();
      expect(connection.calls, ['note 0 400,200 План']);
      expect(find.textContaining('поставити нотатку'), findsNothing);
    });

    testWidgets('скасування, очищення після підтвердження й помилки', (
      tester,
    ) async {
      await open(tester);
      connection.error = 'nothing_to_undo';
      await tester.tap(find.byTooltip('Скасувати мою останню дію'));
      await tester.pump();
      expect(find.text('Помилка: скасовувати вже нічого'), findsOneWidget);

      connection.error = null;
      await tester.tap(find.text('Очистити'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
      expect(connection.calls, ['undo']);
      await tester.tap(find.text('Очистити'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Очистити').last);
      await tester.pumpAndSettle();
      expect(connection.calls, ['undo', 'clear']);
    });

    testWidgets('запрошення показує код та учасників', (tester) async {
      await open(tester);
      await tester.tap(find.text('Запросити'));
      await tester.pumpAndSettle();
      expect(find.byType(QrCodeView), findsOneWidget);
      expect(find.text('012 345'), findsOneWidget);
      expect(find.text("Іван (немає зв'язку)"), findsOneWidget);
    });
  });

  testWidgets('малюнок зберігається як PNG 1600 × 900', (tester) async {
    final board = Board()
      ..replace({
        'items': [
          stroke(
            1,
            points: [
              [0, 0],
              [1600, 900],
            ],
          ),
          {
            'kind': 'note',
            'id': 2,
            'color': 4,
            'point': [100, 100],
            'text': 'Нотатка',
          },
        ],
      });
    final png = (await tester.runAsync(() => renderBoardPng(board)))!;
    // Підпис файлу PNG, а потім ширина й висота в заголовку.
    expect(png.sublist(1, 4), utf8.encode('PNG'));
    final header = ByteData.sublistView(png, 16, 24);
    expect([header.getUint32(0), header.getUint32(4)], [1600, 900]);
  });

  testWidgets('великий екран: спершу як зайти, потім дошка', (tester) async {
    final board = Board();
    Future<void> show(List<Object> people, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: BigScreenView(
            room: ScreenRoom.tryParse({
              'activity': 'board',
              'code': '012345',
              'people': people,
            })!,
            serverUrl: 'http://192.168.0.10:3000',
            board: board,
          ),
        ),
      );
    }

    addTearDown(tester.view.reset);
    for (final size in const [Size(1920, 1080), Size(360, 800)]) {
      await show([], size);
      expect(find.byType(QrCodeView), findsOneWidget);
      expect(find.byType(BoardCanvas), findsNothing);
      await show([
        {'name': 'Оля', 'hasAnswered': false},
      ], size);
      expect(find.byType(BoardCanvas), findsOneWidget);
      expect(find.text('Код 012 345'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
