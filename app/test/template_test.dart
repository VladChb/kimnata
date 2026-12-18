import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/screens/templates_screen.dart';
import 'package:kimnata/template.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const saved = {
  'id': 't1',
  'name': 'Захист',
  'offlinePolicy': 'wait',
  'actions': [
    {
      'deviceId': 'pc1',
      'delaySeconds': 0,
      'action': {'type': 'open_file', 'fileId': 'f1'},
    },
    {
      'deviceId': 'pc2',
      'delaySeconds': 5,
      'action': {'type': 'mute', 'muted': true},
    },
  ],
};

void main() {
  late FakeServer server;
  late RoomConnection connection;

  setUp(() {
    server = FakeServer();
    // З'єднання не відкриваємо, лише підставляємо список ПК.
    connection =
        RoomConnection.controller(serverUrl: 'http://pc:3000', token: 'token')
          ..pcs = [
            (
              deviceId: 'pc1',
              name: 'Ноутбук',
              isOnline: true,
              lastSeenAt: null,
              sound: null,
              items: [(id: 'f1', kind: LaunchKind.file, name: 'Презентація')],
            ),
            (
              deviceId: 'pc2',
              name: 'Другий ПК',
              isOnline: false,
              lastSeenAt: null,
              sound: null,
              items: const [],
            ),
          ];
  });

  Future<void> open(WidgetTester tester, List<Object> templates) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.reply = (request) => request.method == 'GET'
        ? FakeServer.json(200, {'templates': templates})
        : FakeServer.json(200, saved);
    await tester.pumpWidget(
      MaterialApp(
        home: TemplatesScreen(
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
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Вибирає [value] у списку, де зараз показано [current].
  Future<void> choose(WidgetTester tester, String current, String value) async {
    await tap(tester, find.text(current).first);
    await tap(tester, find.text(value).last);
  }

  Object? sentBody(String method) => jsonDecode(
    server.requests.lastWhere((request) => request.method == method).body,
  );

  test('шаблон без змін перетворюється туди й назад', () {
    expect({'id': 't1', ...Template.tryParse(saved)!.toJson()}, saved);
  });

  test('шаблон із невідомою дією не відкривається наполовину', () {
    final broken = {
      ...saved,
      'actions': [
        {
          'deviceId': 'pc1',
          'delaySeconds': 0,
          'action': {'type': 'show_widget'},
        },
      ],
    };
    expect(Template.tryParse(broken), isNull);
  });

  testWidgets('новий шаблон збирається з дій і надсилається', (tester) async {
    await open(tester, []);
    await tap(tester, find.text('Створити шаблон'));

    // Без назви й дій зберегти не можна.
    await tap(tester, find.text('Зберегти'));
    expect(find.textContaining('від 1 до 50'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Захист ');
    await tap(tester, find.text('Зберегти'));
    expect(find.text('Додайте хоча б одну дію'), findsOneWidget);

    await tap(tester, find.text('Додати дію'));
    await tap(tester, find.text('Готово'));
    expect(find.text('Виберіть пристрій'), findsNWidgets(2));
    await choose(tester, 'Виберіть пристрій', 'Ноутбук');
    await choose(tester, 'Відкрити сайт', 'Програма або файл');
    await choose(tester, 'Виберіть програму або файл', 'Презентація');
    await tap(tester, find.text('Готово'));
    expect(find.text('Відкрити «Презентація»'), findsOneWidget);

    await tap(tester, find.text('Додати дію'));
    await choose(tester, 'Виберіть пристрій', 'Другий ПК (офлайн)');
    await choose(tester, 'Відкрити сайт', 'Вимкнути звук');
    final delay = find.widgetWithText(TextField, 'Пауза перед дією, секунд');
    await tester.enterText(delay, '3601');
    await tap(tester, find.text('Готово'));
    expect(find.textContaining('від 0 до 3600'), findsOneWidget);
    await tester.enterText(delay, '5');
    await tap(tester, find.text('Готово'));
    expect(find.text('Другий ПК, пауза 5 с'), findsOneWidget);

    await choose(tester, OfflinePolicy.skip.label, OfflinePolicy.wait.label);
    await tap(tester, find.text('Зберегти'));
    expect(find.text('Шаблони'), findsOneWidget);
    expect(sentBody('POST'), {...saved}..remove('id'));
  });

  testWidgets('порядок дій змінюється перетягуванням', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Захист'));
    final handle = find.byIcon(Icons.drag_handle);
    await tester.timedDrag(
      handle.first,
      const Offset(0, 120),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Зберегти'));

    expect(server.requests.any((r) => r.url.path == '/templates/t1'), isTrue);
    final actions = (sentBody('PUT')! as Map)['actions'] as List;
    expect(actions, (saved['actions']! as List).reversed);
  });

  testWidgets('дію можна відкрити й змінити, решта лишається', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Захист'));
    await tap(tester, find.text('Вимкнути звук'));
    expect(find.text('5'), findsOneWidget);
    await choose(tester, 'Вимкнути звук', 'Гучність');
    await tap(tester, find.text('Готово'));
    expect(find.text('Гучність 50'), findsOneWidget);
    await tap(tester, find.text('Зберегти'));
    final actions = (sentBody('PUT')! as Map)['actions'] as List;
    expect(actions.first, (saved['actions']! as List).first);
    expect((actions.last as Map)['action'], {
      'type': 'set_volume',
      'level': 50,
    });
  });

  testWidgets('незбережені зміни не зникають без запитання', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Захист'));
    await tap(tester, find.byTooltip('Прибрати дію').first);
    await tap(tester, find.byType(BackButton));
    expect(find.text('Вийти без збереження?'), findsOneWidget);
    await tap(tester, find.text('Скасувати'));
    expect(find.text('Зміна шаблону'), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('Вийти'));
    expect(find.text('Шаблони'), findsOneWidget);
    expect(server.requests.map((request) => request.method), ['GET']);
  });

  testWidgets('помилка збереження лишає людину в редакторі', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.text('Захист'));
    server.reply = (_) => FakeServer.json(404, {'error': 'template_not_found'});
    await tap(tester, find.text('Зберегти'));
    expect(find.textContaining('шаблон уже видалено'), findsOneWidget);
    expect(find.text('Зміна шаблону'), findsOneWidget);
  });

  testWidgets('копіювання і видалення з підтвердженням', (tester) async {
    await open(tester, [saved]);
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Копіювати'));
    expect(
      server.requests.any((r) => r.url.path == '/templates/t1/copy'),
      isTrue,
    );
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Видалити'));
    await tap(tester, find.text('Скасувати'));
    expect(server.requests.any((r) => r.method == 'DELETE'), isFalse);
    await tap(tester, find.byTooltip('Ще'));
    await tap(tester, find.text('Видалити'));
    await tap(tester, find.text('Видалити'));
    expect(server.requests.any((r) => r.method == 'DELETE'), isTrue);
  });
}
