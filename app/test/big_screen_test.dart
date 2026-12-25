import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/board.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/screen_room.dart';
import 'package:kimnata/screens/big_screen_view.dart';
import 'package:material_ui/material_ui.dart';

Map<String, Object?> screen(
  String phase, {
  int people = 2,
  bool hasNames = true,
  Map<String, Object?>? question,
  List<Object> top = const [],
}) => {
  'activity': 'quiz',
  'code': '012345',
  'quizName': 'Розминка',
  'phase': phase,
  'people': [
    for (var i = 0; i < people; i++)
      {'name': hasNames ? 'Учасник $i' : null, 'hasAnswered': i == 0},
  ],
  'question': question,
  'top': top,
};

Map<String, Object?> question({Object? result, String text = '2 + 2?'}) => {
  'index': 0,
  'total': 3,
  'text': text,
  'options': ['4', '5'],
  'timer': result == null ? {'remainingMs': 9000, 'paused': true} : null,
  'result': result,
};

void main() {
  Future<void> open(
    WidgetTester tester,
    Map<String, Object?> json, {
    Size size = const Size(1920, 1080),
    String serverUrl = 'http://192.168.0.10:3000',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: BigScreenView(
          room: ScreenRoom.tryParse(json)!,
          serverUrl: serverUrl,
          board: Board(),
        ),
      ),
    );
  }

  Finder handUp() => find.bySemanticsLabel(RegExp('відповідь є'));

  test('незрозуміла кімната відкидається', () {
    expect(ScreenRoom.tryParse(null), isNull);
    expect(ScreenRoom.tryParse(screen('unknown')), isNull);
    expect(ScreenRoom.tryParse({...screen('lobby'), 'code': '12'}), isNull);
  });

  testWidgets('вхід: QR, код, імена та попередження про localhost', (
    tester,
  ) async {
    await open(tester, screen('lobby'));
    expect(
      tester.widget<QrCodeView>(find.byType(QrCodeView)).text,
      'http://192.168.0.10:3000/?code=012345',
    );
    expect(find.text('012 345'), findsOneWidget);
    expect(find.text('Учасник 1'), findsOneWidget);
    expect(find.textContaining('localhost'), findsNothing);
    await open(tester, screen('lobby'), serverUrl: 'http://127.0.0.1:3000');
    expect(find.textContaining('localhost'), findsOneWidget);
  });

  testWidgets('питання: рука в того, хто відповів, а результат пізніше', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, screen('question', question: question()));
    expect(find.text('Пауза, 9 с'), findsOneWidget);
    expect(find.text('Код 012 345'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(handUp(), findsOneWidget);

    await open(
      tester,
      screen(
        'reveal',
        question: question(
          result: {
            'correctOption': 0,
            'explanation': 'Так рахують',
            'counts': [1, 0],
          },
        ),
        top: [
          {'name': 'Учасник 0', 'score': 900, 'place': 1},
        ],
      ),
    );
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text('Так рахують'), findsOneWidget);
    expect(find.text('1. Учасник 0: 900'), findsOneWidget);
    expect(handUp(), findsNothing);
    semantics.dispose();
  });

  testWidgets('довге питання й сто учасників вміщуються всюди', (tester) async {
    final json = screen(
      'question',
      people: 100,
      question: question(text: 'Дуже довге питання ' * 15),
    );
    for (final size in const [Size(1920, 1080), Size(360, 800)]) {
      await open(tester, json, size: size);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('без імен у рейтингу підсумок нікого не називає', (tester) async {
    await open(tester, screen('finished', hasNames: false));
    expect(find.text('Вікторину завершено'), findsOneWidget);
    expect(find.textContaining('Учасник'), findsNothing);
  });
}
