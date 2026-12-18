import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/account.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/main.dart';
import 'package:kimnata/system_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _FakeController implements SystemController {
  @override
  Future<void> openUrl(Uri url) async {}

  @override
  Future<void> turnSlide(SlideDirection direction) async {}
}

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(WidgetTester tester, {SystemController? controller}) async {
    final account = Account(api: server.api, store: FakeSecretStore());
    await tester.pumpWidget(
      KimnataApp(account: account, systemController: controller),
    );
    await account.load();
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, String email, String password) async {
    await tester.enterText(find.widgetWithText(TextField, 'Пошта'), email);
    await tester.enterText(find.widgetWithText(TextField, 'Пароль'), password);
  }

  testWidgets('вхід відкриває пульт, а вихід повертає назад', (tester) async {
    await open(tester);
    await fill(tester, 'me@example.com', 'my password');
    await tester.tap(find.text('Увійти'));
    await tester.pumpAndSettle();
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.text('Пульт'), findsOneWidget);
    // На телефоні команди виконувати нікому.
    expect(find.text('Цей ПК'), findsNothing);

    await tester.tap(find.text('Вийти'));
    await tester.pumpAndSettle();
    expect(find.text('Увійти'), findsOneWidget);
  });

  testWidgets('на ПК є роль «Цей ПК»', (tester) async {
    await open(tester, controller: _FakeController());
    await fill(tester, 'me@example.com', 'my password');
    await tester.tap(find.text('Створити обліковий запис'));
    await tester.pumpAndSettle();
    expect(server.requests.first.url.path, '/auth/register');
    expect(find.text('Цей ПК'), findsOneWidget);
  });

  testWidgets('неправильні дані не надсилаються', (tester) async {
    await open(tester);
    await fill(tester, 'me@example.com', 'short');
    await tester.tap(find.text('Увійти'));
    await tester.pump();
    expect(find.textContaining('щонайменше 8 символів'), findsOneWidget);

    await fill(tester, 'me@example.com', 'my password');
    await tester.enterText(
      find.widgetWithText(TextField, 'Адреса сервера'),
      'http://example.com',
    );
    await tester.tap(find.text('Увійти'));
    await tester.pump();
    expect(find.textContaining('потрібен https://'), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('помилка сервера показується українською', (tester) async {
    server.reply = (_) =>
        FakeServer.json(401, {'error': 'invalid_credentials'});
    await open(tester);
    await fill(tester, 'me@example.com', 'my password');
    await tester.tap(find.text('Увійти'));
    await tester.pumpAndSettle();
    expect(find.text('Помилка: неправильна пошта або пароль'), findsOneWidget);
    expect(find.text('Увійти'), findsOneWidget);
  });
}
