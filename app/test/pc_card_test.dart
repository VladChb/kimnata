import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/screens/pc_card.dart';
import 'package:kimnata/system_controller.dart';
import 'package:material_ui/material_ui.dart';

/// Найдовша дозволена назва: 50 символів.
final longName = 'Презентація '.padRight(50, 'я');

void main() {
  late List<Object> sent;
  setUp(() => sent = []);

  Future<void> show(
    WidgetTester tester, {
    required bool isOnline,
    bool isScreenOnly = false,
    Sound? sound = (level: 30, isMuted: false),
  }) {
    // Ширина невеликого телефона: кнопки мають поміститися.
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              PcCard(
                pc: (
                  deviceId: 'id',
                  name: 'ПК',
                  isScreenOnly: isScreenOnly,
                  isOnline: isOnline,
                  lastSeenAt: null,
                  sound: sound,
                  items: [
                    (
                      id: 'a1',
                      kind: LaunchKind.app,
                      name: 'PowerPoint',
                      isPhoto: false,
                    ),
                    (
                      id: 'f1',
                      kind: LaunchKind.file,
                      name: longName,
                      isPhoto: false,
                    ),
                  ],
                ),
                onAction: (action) => sent.add(action.toJson()),
                onOpenSite: () => sent.add('site'),
                onRename: () => sent.add('rename'),
                onRemove: () => sent.add('remove'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> tapCommands(WidgetTester tester) async {
    for (final label in ['Назад', 'Вперед', 'Чорний екран']) {
      await tester.tap(find.text(label));
    }
    for (final label in [
      'Попередній трек',
      'Пауза або відтворення',
      'Наступний трек',
    ]) {
      await tester.tap(find.byTooltip(label));
    }
  }

  testWidgets('кожна кнопка надсилає свою команду', (tester) async {
    await show(tester, isOnline: true);
    await tapCommands(tester);
    expect(sent, [
      {'type': 'slides', 'command': 'previous'},
      {'type': 'slides', 'command': 'next'},
      {'type': 'slides', 'command': 'black'},
      {'type': 'media', 'command': 'previous'},
      {'type': 'media', 'command': 'play_pause'},
      {'type': 'media', 'command': 'next'},
    ]);
    expect(
      sent.map((json) => DeviceAction.tryParse(json)),
      everyElement(isNotNull),
    );
  });

  testWidgets('один рух повзунка надсилає одну команду', (tester) async {
    await show(tester, isOnline: true);
    expect(find.text('Гучність: 30'), findsOneWidget);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    for (var i = 0; i < 5; i++) {
      await finger.moveBy(const Offset(15, 0));
      await tester.pump();
    }
    // Новини від сервера посеред руху не збивають повзунок.
    await show(tester, isOnline: true);
    expect(find.text('Гучність: 30'), findsNothing);
    expect(sent, isEmpty);
    await finger.up();
    await tester.pump();
    expect(sent, hasLength(1));
    final level = (sent.single as Map)['level'] as int;
    expect(level, inInclusiveRange(51, 100));
    expect(find.text('Гучність: $level'), findsOneWidget);

    // Команда не вдалася: ПК і далі має 30, повзунок повертається.
    await show(tester, isOnline: true);
    expect(find.text('Гучність: 30'), findsOneWidget);
  });

  testWidgets('кнопка звуку просить протилежне до стану ПК', (tester) async {
    await show(tester, isOnline: true);
    await tester.tap(find.text('Вимкнути звук'));
    await show(tester, isOnline: true, sound: (level: 30, isMuted: true));
    await tester.tap(find.text('Увімкнути звук'));
    expect(sent, [
      {'type': 'mute', 'muted': true},
      {'type': 'mute', 'muted': false},
    ]);
  });

  testWidgets('сон і вимкнення потребують підтвердження', (tester) async {
    await show(tester, isOnline: true);
    for (final (label, button, command) in [
      ('Сон', 'Приспати', 'sleep'),
      ('Вимкнути ПК', 'Вимкнути', 'shutdown'),
    ]) {
      sent.clear();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining('«ПК»?'), findsOneWidget);
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(sent, [
        {'type': 'power', 'command': command},
      ]);
    }
  });

  testWidgets('програма й файл надсилають лише свій номер', (tester) async {
    await show(tester, isOnline: true);
    await tester.tap(find.text('PowerPoint'));
    await tester.tap(find.text(longName));
    expect(sent, [
      {'type': 'open_app', 'appId': 'a1'},
      {'type': 'open_file', 'fileId': 'f1'},
    ]);
  });

  testWidgets('блокування не перепитує', (tester) async {
    await show(tester, isOnline: true);
    await tester.tap(find.text('Заблокувати'));
    expect(sent, [
      {'type': 'power', 'command': 'lock'},
    ]);
  });

  testWidgets('офлайн-ПК можна видалити, але не можна керувати ним', (
    tester,
  ) async {
    await show(tester, isOnline: false);
    await tapCommands(tester);
    await tester.tap(find.text('Відкрити сайт'));
    await tester.tap(find.text('Вимкнути звук'));
    for (final label in ['PowerPoint', 'Заблокувати', 'Сон', 'Вимкнути ПК']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.byType(AlertDialog), findsNothing);
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    expect(sent, isEmpty);
    await tester.tap(find.byTooltip('Видалити'));
    expect(sent, ['remove']);
  });

  testWidgets('віджет налаштовується і надсилається', (tester) async {
    await show(tester, isOnline: true);
    await tester.tap(find.text('Сховати віджет'));
    await tester.tap(find.text('Показати віджет'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Годинник'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Таймер').last);
    await tester.pumpAndSettle();

    // Нуль хвилин надіслати не можна.
    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(find.text('Ціле число від 1 до 1440'), findsOneWidget);
    await tester.ensureVisible(find.text('Показати'));
    await tester.tap(find.text('Показати'));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));

    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.byTooltip('Фон: чорний'));
    await tester.pumpAndSettle();
    expect(find.text('5:00'), findsOneWidget);
    await tester.ensureVisible(find.text('Показати'));
    await tester.tap(find.text('Показати'));
    await tester.pumpAndSettle();
    expect(sent, [
      {
        'type': 'show_widget',
        'widget': {'kind': 'none'},
      },
      {
        'type': 'show_widget',
        'widget': {
          'kind': 'timer',
          'seconds': 300,
          'color': '#FFFFFF',
          'background': '#000000',
          'size': 'large',
        },
      },
    ]);
  });

  testWidgets('телефон у ролі екрана має лише кнопки віджетів', (tester) async {
    await show(tester, isOnline: true, isScreenOnly: true);
    expect(find.text('Показати віджет'), findsOneWidget);
    expect(find.text('Вперед'), findsNothing);
    expect(find.text('Відкрити сайт'), findsNothing);
  });
}
