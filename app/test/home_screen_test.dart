import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/screens/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  Future<void> openRemote(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          api: FakeServer().api,
          // На цьому порту нікого немає: сервер для перевірки не потрібен.
          session: const (
            serverUrl: 'http://127.0.0.1:1',
            token: 'token',
            email: 'me@example.com',
          ),
          onLogout: () => fail('вихід з облікового запису не потрібен'),
        ),
      ),
    );
    await tester.tap(find.text('Пульт'));
    await tester.pump();
    expect(find.text('Адреса сайту'), findsOneWidget);
    // «Вийти» закриває обліковий запис, тому в пульті його немає.
    expect(find.text('Вийти'), findsNothing);
  }

  void expectMenu() {
    expect(find.text('Шаблони'), findsOneWidget);
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
  }

  testWidgets('стрілка «назад» повертає з пульта в меню', (tester) async {
    await openRemote(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expectMenu();
  });

  testWidgets('системна кнопка «назад» не закриває застосунок', (tester) async {
    await openRemote(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expectMenu();
  });
}
