import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/screens/device_dialogs.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  /// Показує кнопку, яка відкриває вікно, і натискає її.
  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext context) show,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('Відкрити'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Відкрити'));
    await tester.pumpAndSettle();
  }

  testWidgets('нова назва повертається без зайвих пробілів', (tester) async {
    String? name;
    await open(
      tester,
      (context) async => name = await askDeviceName(context, 'Laptop'),
    );
    // Порожню назву зберегти не можна.
    await tester.enterText(find.byType(TextField), '  ');
    await tester.tap(find.text('Зберегти'));
    await tester.pumpAndSettle();
    expect(find.text('Нова назва'), findsOneWidget);

    await tester.enterText(find.byType(TextField), ' Домашній ПК ');
    await tester.tap(find.text('Зберегти'));
    await tester.pumpAndSettle();
    expect(name, 'Домашній ПК');
  });

  testWidgets('видалення потребує явного підтвердження', (tester) async {
    bool? answer;
    Future<void> ask(BuildContext context) async =>
        answer = await confirmDeviceRemoval(context, 'Laptop');

    await open(tester, ask);
    expect(find.text('Видалити «Laptop»?'), findsOneWidget);
    await tester.tap(find.text('Скасувати'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);

    // Натискання повз вікно теж означає «ні».
    await open(tester, ask);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answer, isFalse);

    await open(tester, ask);
    await tester.tap(find.text('Видалити'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  test('запити містять номер пристрою та токен', () async {
    final server = FakeServer();
    const url = 'http://192.168.0.10:3000';
    await server.api.renameDevice(url, 'secret-token', 'device-1', 'Новий');
    await server.api.removeDevice(url, 'secret-token', 'device-1');
    expect(server.requests.map((request) => request.method), [
      'PATCH',
      'DELETE',
    ]);
    for (final request in server.requests) {
      expect(request.url.path, '/devices/device-1');
      expect(request.headers['authorization'], 'Bearer secret-token');
    }
  });
}
