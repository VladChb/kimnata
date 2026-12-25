import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/screens/session_history_screen.dart';
import 'package:kimnata/screens/summary_screen.dart';
import 'package:kimnata/session_summary.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const session = (
  serverUrl: 'http://pc:3000',
  token: 'token',
  email: 'me@example.com',
);

const summary = {
  'id': 's1',
  'name': 'Розминка: 1/2',
  'createdAt': '2026-12-18T12:00:00.000Z',
  'participants': [
    {'name': 'Оля', 'score': 900, 'place': 1},
    {'name': 'Іван', 'score': 0, 'place': 2},
  ],
  'questions': [
    {'text': 'Легке?', 'correctAnswer': 'Так', 'correctCount': 2},
    {'text': 'Важке?', 'correctAnswer': 'Ні', 'correctCount': 0},
  ],
};

void main() {
  const csv = [0xEF, 0xBB, 0xBF, 0x41];
  late FakeServer server;

  setUp(() {
    server = FakeServer()
      ..reply = (request) => switch (request.url.path) {
        '/sessions' => FakeServer.json(200, {
          'sessions': [
            {...summary, 'activity': 'quiz', 'participantCount': 2},
          ],
        }),
        '/sessions/s1/summary' => FakeServer.json(200, summary),
        '/sessions/s1/csv' => http.Response.bytes(csv, 200),
        _ => FakeServer.json(404, {'error': 'session_not_found'}),
      };
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  test('підсумок: найважчі першими, відсоток і назва файлу', () {
    final parsed = SessionSummary.tryParse(summary)!;
    expect(parsed.hardestFirst.map((q) => q.text), ['Важке?', 'Легке?']);
    expect(parsed.correctPercent, 50);
    // Знаки «:» та «/» у назві файлу заборонено.
    expect(parsed.fileName, 'Розминка  1 2 2026-12-18.csv');
    expect(SessionSummary.tryParse({...summary, 'createdAt': '?'}), isNull);
  });

  testWidgets('минула гра відкриває свій підсумок', (tester) async {
    await open(tester, SessionHistoryScreen(api: server.api, session: session));
    expect(find.textContaining('учасників: 2'), findsOneWidget);
    await tester.tap(find.text('Розминка: 1/2'));
    await tester.pumpAndSettle();
    expect(find.text('1. Оля'), findsOneWidget);
    expect(find.text('0 з 2'), findsOneWidget);
    expect(find.textContaining('50%'), findsOneWidget);
  });

  testWidgets('CSV зберігається без змін, а помилку запису видно', (
    tester,
  ) async {
    Uint8List? saved;
    var isBusy = false;
    await open(
      tester,
      SummaryScreen(
        api: server.api,
        session: session,
        sessionId: 's1',
        save: (_, bytes) async {
          if (isBusy) throw const FileSystemException();
          saved = bytes;
          return true;
        },
      ),
    );
    await tester.tap(find.text('Зберегти CSV'));
    await tester.pumpAndSettle();
    // Позначка кодування на початку має лишитися, вона потрібна Excel.
    expect(saved, csv);
    expect(find.text('Таблицю збережено'), findsOneWidget);
    isBusy = true;
    await tester.tap(find.text('Зберегти CSV'));
    await tester.pumpAndSettle();
    expect(find.textContaining('відкрито в Excel'), findsOneWidget);
  });

  testWidgets('чужий або видалений підсумок дає зрозумілу помилку', (
    tester,
  ) async {
    await open(
      tester,
      SummaryScreen(api: server.api, session: session, sessionId: 'other'),
    );
    expect(find.textContaining('Помилка'), findsOneWidget);
    expect(find.text('Спробувати ще раз'), findsOneWidget);
  });
}
