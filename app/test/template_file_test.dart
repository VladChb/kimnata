import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/screens/templates_screen.dart';
import 'package:kimnata/template.dart';
import 'package:kimnata/template_file.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'template_run_test.dart' show FakeConnection;

RemotePc pc(String id, String name) => (
  deviceId: id,
  name: name,
  isScreenOnly: false,
  isOnline: true,
  lastSeenAt: null,
  sound: null,
  items: const [],
);

TemplateAction item(String deviceId, DeviceAction action, [int delay = 0]) =>
    TemplateAction(deviceId: deviceId, delaySeconds: delay, action: action);

final template = Template(
  id: 't1',
  name: 'Захист: проєкт',
  offlinePolicy: OfflinePolicy.wait,
  scene: RoomScene.defence,
  schedule: const TemplateSchedule(days: [1], time: '08:30', isEnabled: true),
  actions: [
    item('a', const MuteAction(true)),
    item('b', const VolumeAction(20), 5),
    item('a', const LaunchAction(LaunchKind.file, 'f1')),
  ],
);

void main() {
  final pcs = [pc('a', 'Ноутбук'), pc('b', 'Планшет')];
  Map<String, Object?> decode(Uint8List bytes) =>
      jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
  Uint8List encode(Object json) => utf8.encode(jsonEncode(json));

  test('файл не містить номерів пристроїв і розкладу', () {
    final bytes = TemplateFile.encode(template, pcs);
    final json = decode(bytes);
    expect(json['devices'], ['Ноутбук', 'Планшет']);
    expect(json.keys, isNot(contains('id')));
    expect(json.keys, isNot(contains('schedule')));
    expect(utf8.decode(bytes), isNot(contains('deviceId')));

    final file = TemplateFile.tryParse(bytes)!;
    final copy = file.toTemplate(['x', 'y']);
    expect(copy.id, isNull);
    expect(copy.schedule, isNull);
    expect(copy.offlinePolicy, OfflinePolicy.wait);
    expect(copy.scene, RoomScene.defence);
    expect(copy.actions.map((item) => item.deviceId), ['x', 'y', 'x']);
    expect(copy.actions[1].delaySeconds, 5);
    expect(copy.actions[1].action.toJson(), const VolumeAction(20).toJson());
  });

  test('пошкоджений або чужий файл відхиляється', () {
    final good = decode(TemplateFile.encode(template, pcs));
    final action = (good['actions']! as List<Object?>).first! as Map;
    for (final bad in <Object>[
      [],
      {...good, 'format': 'інше'},
      {...good, 'version': 2},
      {...good, 'offlinePolicy': 'explode'},
      {...good, 'actions': <Object>[]},
      {
        ...good,
        'devices': [1, 2],
      },
      for (final change in <Map<String, Object>>[
        {'device': 2},
        {'device': -1},
        {'delaySeconds': 3601},
        {
          'action': {'type': 'shell', 'command': 'format c:'},
        },
      ])
        {
          ...good,
          'actions': [
            {...action, ...change},
          ],
        },
      {...good, 'actions': List.filled(Template.maxActions + 1, action)},
    ]) {
      expect(TemplateFile.tryParse(encode(bad)), isNull, reason: '$bad');
    }
    expect(TemplateFile.tryParse(Uint8List.fromList([0xFF, 0xFE])), isNull);
  });

  test('назва файлу підходить для Windows', () {
    expect(templateFileName('Захист: 1/2?'), 'Захист_ 1_2_.json');
  });

  group('екран', () {
    late FakeServer server;
    late FakeConnection connection;
    late List<(String, Uint8List)> saved;
    Uint8List? picked;

    setUp(() {
      server = FakeServer();
      connection = FakeConnection()..pcs = pcs;
      saved = [];
      picked = null;
      server.reply = (request) => request.method == 'POST'
          ? FakeServer.json(201, {'id': 't2'})
          : FakeServer.json(200, {
              'templates': [
                {'id': 't1', ...template.toJson()},
              ],
            });
    });

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
            save: (name, bytes) async {
              saved.add((name, bytes));
              return true;
            },
            pick: () async => picked,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('шаблон зберігається у файл', (tester) async {
      await open(tester);
      await tap(tester, find.byTooltip('Ще'));
      await tap(tester, find.text('Зберегти у файл'));
      expect(saved.single.$1, 'Захист_ проєкт.json');
      expect(TemplateFile.tryParse(saved.single.$2), isNotNull);
      expect(find.text('Шаблон збережено у файл'), findsOneWidget);
    });

    testWidgets('з файлу: спершу пристрої, потім редактор', (tester) async {
      // У власника один пристрій з такою назвою, а другого немає.
      connection.pcs = [pc('mine', 'Ноутбук'), pc('other', 'Проєктор')];
      picked = TemplateFile.encode(template, pcs);
      await open(tester);
      await tap(tester, find.text('Відкрити з файлу'));
      final next = find.widgetWithText(FilledButton, 'Далі');
      expect(tester.widget<FilledButton>(next).onPressed, isNull);

      await tap(tester, find.byType(DropdownButton<String>).last);
      await tap(tester, find.text('Проєктор').last);
      // Файл f1 був на чужому ПК.
      expect(find.textContaining('Замініть їх у редакторі'), findsOneWidget);
      await tap(tester, next);

      // Без згоди людини нічого не збережено.
      expect(find.text('Новий шаблон'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
      await tap(tester, find.text('Зберегти'));
      final body = jsonDecode(
        server.requests.singleWhere((r) => r.method == 'POST').body,
      );
      expect((body as Map)['actions'], hasLength(3));
      expect(
        [for (final item in body['actions'] as List) (item as Map)['deviceId']],
        ['mine', 'other', 'mine'],
      );
    });

    testWidgets('не шаблон: пояснення замість помилки', (tester) async {
      await open(tester);
      // Людина закрила вікно вибору.
      await tap(tester, find.text('Відкрити з файлу'));
      expect(find.byType(SnackBar), findsNothing);
      picked = encode({'hello': 'world'});
      await tap(tester, find.text('Відкрити з файлу'));
      expect(find.textContaining('не файл шаблону'), findsOneWidget);
    });
  });
}
