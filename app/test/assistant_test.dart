import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/screens/quizzes_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

void main() {
  late FakeServer server;
  late bool isEnabled;
  late http.Response suggestions;

  setUp(() {
    server = FakeServer();
    isEnabled = true;
    suggestions = FakeServer.json(502, {'error': 'assistant_failed'});
    server.reply = (request) => switch ((request.method, request.url.path)) {
      ('GET', '/assistant') => FakeServer.json(200, {'enabled': isEnabled}),
      ('POST', '/assistant/questions') => suggestions,
      ('POST', '/quizzes') => FakeServer.json(201, {'id': 'q1'}),
      _ => FakeServer.json(200, {'quizzes': <Object>[]}),
    };
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: QuizzesScreen(
          api: server.api,
          session: const (
            serverUrl: 'http://pc:3000',
            token: 'token',
            email: 'me@example.com',
          ),
          connection: FakeConnection(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final button = find.text('Запропонувати питання (ШІ)');

  testWidgets('без ключа на сервері кнопки немає', (tester) async {
    isEnabled = false;
    await open(tester);
    expect(button, findsNothing);
    expect(find.text('Створити вікторину'), findsOneWidget);
  });

  testWidgets('питання ШІ зберігає лише людина після перевірки', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, button);
    await tap(tester, find.text('Запропонувати'));
    expect(find.text('Напишіть тему'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Річки України');
    await tap(tester, find.text('Запропонувати'));
    expect(find.textContaining('ШІ не відповів'), findsOneWidget);

    suggestions = FakeServer.json(200, {
      'questions': [
        {
          'text': 'Найдовша річка?',
          'options': ['Дніпро', 'Десна'],
          'correctOption': 0,
          'explanation': '',
        },
        {'text': 'зіпсоване'},
      ],
    });
    await tap(tester, find.text('Запропонувати'));
    expect(jsonDecode(server.requests.last.body), {
      'topic': 'Річки України',
      'count': 5,
    });
    expect(find.text('Нова вікторина'), findsOneWidget);
    expect(find.textContaining('Найдовша річка?'), findsOneWidget);

    // Вийти без збереження можна лише після підтвердження.
    await tap(tester, find.byType(BackButton));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Скасувати'),
      ),
    );
    await tap(tester, find.text('Зберегти'));
    final saved = server.requests.singleWhere(
      (r) => r.url.path == '/quizzes' && r.method == 'POST',
    );
    expect((jsonDecode(saved.body) as Map)['questions'], hasLength(1));
  });
}
