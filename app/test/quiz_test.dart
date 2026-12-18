import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/quiz.dart';
import 'package:kimnata/quiz_library.dart';
import 'package:kimnata/screens/quizzes_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

const saved = {
  'id': 'q1',
  'name': 'Розминка',
  'category': 'geography',
  'questions': [
    {
      'text': 'Столиця Франції?',
      'options': ['Ліон', 'Париж'],
      'correctOption': 1,
      'explanation': 'Париж стоїть на Сені.',
    },
    {
      'text': '2 + 2?',
      'options': ['4', '5', '6'],
      'correctOption': 0,
      'explanation': '',
    },
  ],
};

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(WidgetTester tester, List<Object> quizzes) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.reply = (request) => request.method == 'GET'
        ? FakeServer.json(200, {'quizzes': quizzes})
        : FakeServer.json(200, saved);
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

  Finder field(String label) => find.widgetWithText(TextField, label);

  Map<String, Object?> sentBody(String method) =>
      jsonDecode(server.requests.lastWhere((r) => r.method == method).body)
          as Map<String, Object?>;

  bool wasSent(String method) => server.requests.any((r) => r.method == method);

  test('вікторина без змін перетворюється туди й назад', () {
    expect({'id': 'q1', ...Quiz.tryParse(saved)!.toJson()}, saved);
  });

  test('вікторина з незрозумілим питанням не відкривається наполовину', () {
    final good = (saved['questions']! as List).first as Map;
    for (final broken in [
      {...good, 'correctOption': 2},
      {
        ...good,
        'options': ['Ліон', 5],
      },
      {...good}..remove('explanation'),
    ]) {
      expect(
        Quiz.tryParse({
          ...saved,
          'questions': [good, broken],
        }),
        isNull,
      );
    }
  });

  test('готові вікторини відповідають обмеженням сервера', () {
    for (final quiz in quizLibrary) {
      expect(quiz.name.length, inInclusiveRange(1, 50));
      for (final question in quiz.questions) {
        final options = question.options;
        expect(question.text.length, lessThanOrEqualTo(300));
        expect(question.explanation.length, lessThanOrEqualTo(500));
        expect(options.length, inInclusiveRange(2, 6));
        expect(options.every((o) => o.length <= 100), isTrue);
        expect(options.toSet(), hasLength(options.length));
        expect(question.correctOption, inInclusiveRange(0, options.length - 1));
      }
    }
  });

  testWidgets('нова вікторина збирається з питань і надсилається', (
    tester,
  ) async {
    await open(tester, []);
    await tap(tester, find.text('Створити вікторину'));
    await tap(tester, find.text('Зберегти'));
    expect(find.textContaining('від 1 до 50'), findsOneWidget);
    await tester.enterText(field('Назва вікторини'), ' Розминка ');
    await tap(tester, find.text('Зберегти'));
    expect(find.text('Додайте хоча б одне питання'), findsOneWidget);

    await tap(tester, find.text('Додати питання'));
    await tap(tester, find.text('Готово'));
    expect(find.text('Напишіть питання'), findsOneWidget);
    await tester.enterText(field('Питання'), 'Столиця Франції?');
    await tap(tester, find.text('Готово'));
    expect(find.text('Потрібно щонайменше 2 варіанти'), findsOneWidget);
    // Перший варіант лишаємо порожнім: він не має збити номер правильного.
    await tester.enterText(field('Варіант 2'), 'Ліон');
    await tester.enterText(field('Варіант 3'), ' ліон ');
    await tap(tester, find.text('Готово'));
    expect(find.text('Варіанти не мають повторюватися'), findsOneWidget);
    await tester.enterText(field('Варіант 3'), 'Париж');
    await tap(tester, find.text('Готово'));
    expect(find.text('Позначте правильну відповідь'), findsOneWidget);
    await tap(tester, find.byType(Radio<TextEditingController>).at(2));
    await tester.enterText(
      field("Пояснення (необов'язково)"),
      'Париж стоїть на Сені.',
    );
    await tap(tester, find.text('Готово'));
    expect(find.text('1. Столиця Франції?'), findsOneWidget);
    expect(find.text('Відповідь: Париж'), findsOneWidget);

    await tap(tester, find.text('Інше'));
    await tap(tester, find.text('Географія').last);
    await tap(tester, find.text('Зберегти'));
    expect(find.text('Вікторини'), findsOneWidget);
    expect(sentBody('POST'), {
      'name': 'Розминка',
      'category': 'geography',
      'questions': [(saved['questions']! as List).first],
    });
  });

  testWidgets('прибраний варіант не збиває правильну відповідь', (
    tester,
  ) async {
    await open(tester, [
      {
        ...saved,
        'questions': [
          {...(saved['questions']! as List).last as Map, 'correctOption': 2},
        ],
      },
    ]);
    await tap(tester, find.text('Розминка'));
    await tap(tester, find.text('1. 2 + 2?'));
    await tap(tester, find.byTooltip('Прибрати варіант 1'));
    // Коли лишилося 2 варіанти, прибирати далі не можна.
    expect(find.byTooltip('Прибрати варіант 1'), findsNothing);
    await tap(tester, find.text('Готово'));
    expect(find.text('Відповідь: 6'), findsOneWidget);
    await tap(tester, find.text('Зберегти'));
    expect(server.requests.any((r) => r.url.path == '/quizzes/q1'), isTrue);
    final question = (sentBody('PUT')['questions']! as List).single as Map;
    expect(question['options'], ['5', '6']);
    expect(question['correctOption'], 1);
  });

  testWidgets('якщо прибрати правильний варіант, його треба вибрати знову', (
    tester,
  ) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Розминка'));
    await tap(tester, find.text('2. 2 + 2?'));
    await tap(tester, find.byTooltip('Прибрати варіант 1'));
    await tap(tester, find.text('Готово'));
    expect(find.text('Позначте правильну відповідь'), findsOneWidget);
  });

  testWidgets('порядок питань змінюється перетягуванням', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Розминка'));
    await tester.timedDrag(
      find.byIcon(Icons.drag_handle).first,
      const Offset(0, 120),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Зберегти'));
    expect(
      sentBody('PUT')['questions'],
      (saved['questions']! as List).reversed,
    );
  });

  testWidgets('незбережене питання не зникає без запитання', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Розминка'));
    await tap(tester, find.text('1. Столиця Франції?'));
    await tester.enterText(field('Питання'), 'Столиця Італії?');
    await tester.pump();
    await tap(tester, find.byType(BackButton));
    expect(find.text('Вийти без збереження?'), findsOneWidget);
    await tap(tester, find.text('Скасувати'));
    expect(find.text('Зміна питання'), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('Вийти'));
    expect(find.text('1. Столиця Франції?'), findsOneWidget);
    expect(wasSent('PUT'), isFalse);
  });

  testWidgets('готова вікторина відкривається копією й не зберігається сама', (
    tester,
  ) async {
    await open(tester, []);
    await tap(tester, find.text('Географія світу'));
    expect(find.text('Нова вікторина'), findsOneWidget);
    expect(wasSent('POST'), isFalse);
    await tap(tester, find.byTooltip('Прибрати питання').first);
    await tap(tester, find.text('Зберегти'));
    expect(
      sentBody('POST')['questions'],
      hasLength(quizLibrary.first.questions.length - 1),
    );
  });

  testWidgets('копіювання і видалення з підтвердженням', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Копіювати'));
    expect(
      server.requests.any((r) => r.url.path == '/quizzes/q1/copy'),
      isTrue,
    );
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Видалити'));
    await tap(tester, find.text('Скасувати'));
    expect(wasSent('DELETE'), isFalse);
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Видалити'));
    await tap(tester, find.text('Видалити'));
    expect(wasSent('DELETE'), isTrue);
  });

  testWidgets('помилка збереження лишає людину в редакторі', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Розминка'));
    server.reply = (_) => FakeServer.json(404, {'error': 'quiz_not_found'});
    await tap(tester, find.text('Зберегти'));
    expect(find.textContaining('вікторину вже видалено'), findsOneWidget);
    expect(find.text('Зміна вікторини'), findsOneWidget);
  });
}
