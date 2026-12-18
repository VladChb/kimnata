import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/screens/pc_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<Object> sent;
  setUp(() => sent = []);

  Future<void> show(WidgetTester tester, {required bool isOnline}) {
    // Ширина невеликого телефона: кнопки мають поміститися.
    tester.view.physicalSize = const Size(320, 800);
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
                  isOnline: isOnline,
                  lastSeenAt: null,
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

  testWidgets('офлайн-ПК можна видалити, але не можна керувати ним', (
    tester,
  ) async {
    await show(tester, isOnline: false);
    await tapCommands(tester);
    await tester.tap(find.text('Відкрити сайт'));
    expect(sent, isEmpty);
    await tester.tap(find.byTooltip('Видалити'));
    expect(sent, ['remove']);
  });
}
