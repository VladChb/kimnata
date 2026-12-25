import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/error_text.dart';
import 'package:kimnata/screens/home_screen.dart';
import 'package:kimnata/screens/quizzes_screen.dart';
import 'package:kimnata/screens/templates_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

const session = (
  serverUrl: 'http://pc:3000',
  token: 'token',
  email: 'me@example.com',
);

String templates(String name) => jsonEncode({
  'templates': [
    {'id': 't1', 'name': name, 'offlinePolicy': 'skip', 'actions': <Object>[]},
  ],
});

final quizzes = jsonEncode({
  'quizzes': [
    {
      'id': 'q1',
      'name': 'Столиці',
      'category': 'geography',
      'questions': <Object>[],
    },
  ],
});

void main() {
  late FakeServer server;
  late FakeConnection connection;

  setUp(() {
    connection = FakeConnection();
    server = FakeServer()
      ..reply = ((_) => throw http.ClientException('offline'));
  });

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  testWidgets('без сервера шаблони беруться з копії, а потім оновлюються', (
    tester,
  ) async {
    server.cache.values['templates'] = templates('Старий вечір');
    await show(
      tester,
      TemplatesScreen(
        api: server.api,
        session: session,
        connection: connection,
      ),
    );
    expect(find.text('Старий вечір'), findsOneWidget);
    expect(find.textContaining(savedCopyNote), findsOneWidget);

    server.reply = (_) =>
        http.Response.bytes(utf8.encode(templates('Новий вечір')), 200);
    await tester.tap(find.text('Спробувати ще раз'));
    await tester.pumpAndSettle();
    expect(find.text('Старий вечір'), findsNothing);
    expect(find.text('Новий вечір'), findsOneWidget);
    expect(find.textContaining(savedCopyNote), findsNothing);
  });

  testWidgets('без сервера вікторини беруться з копії', (tester) async {
    server.cache.values['quizzes'] = quizzes;
    await show(
      tester,
      QuizzesScreen(api: server.api, session: session, connection: connection),
    );
    expect(find.text('Столиці'), findsOneWidget);
    expect(find.textContaining(savedCopyNote), findsOneWidget);
  });

  testWidgets('головний екран показує шаблони з копії', (tester) async {
    server.cache.values['templates'] = templates('Вечір');
    await show(
      tester,
      HomeScreen(
        api: server.api,
        session: session,
        onLogout: () {},
        onChangeServer: (_) async {},
        connect: (_) => connection,
      ),
    );
    expect(find.text('Вечір'), findsOneWidget);
    expect(find.textContaining(savedCopyNote), findsOneWidget);
  });

  testWidgets('інша помилка копію не показує', (tester) async {
    server.cache.values['templates'] = templates('Вечір');
    server.reply = (_) => FakeServer.json(401, {'error': 'unauthorized'});
    await show(
      tester,
      TemplatesScreen(
        api: server.api,
        session: session,
        connection: connection,
      ),
    );
    expect(find.text('Вечір'), findsNothing);
  });
}
