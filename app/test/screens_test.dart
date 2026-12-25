import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/account.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/device_pairing.dart';
import 'package:kimnata/launch_items.dart';
import 'package:kimnata/main.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/room_connection.dart';
import 'package:kimnata/system_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _FakeController implements SystemController {
  @override
  Future<void> openUrl(Uri url) async {}

  @override
  Future<void> launch(LaunchKind kind, String path) async {}

  @override
  Future<void> controlSlides(SlideCommand command) async {}

  @override
  Future<void> controlMedia(MediaCommand command) async {}

  @override
  Future<void> setVolume(int level) async {}

  @override
  Future<void> setMuted(bool isMuted) async {}

  @override
  Future<Sound?> readSound() async => null;

  @override
  Future<void> controlPower(PowerCommand command) async {}

  @override
  Future<void> showScreen(bool isFull) async {}
}

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(
    WidgetTester tester, {
    SystemController? controller,
    Map<String, String> saved = const {},
  }) async {
    final store = FakeSecretStore({
      'serverUrl': 'http://192.168.0.10:3000',
      ...saved,
    });
    final account = Account(api: server.api, store: store);
    final pairing = DevicePairing(api: server.api, store: store);
    await tester.pumpWidget(
      KimnataApp(
        api: server.api,
        account: account,
        pairing: pairing,
        launchItems: LaunchItems(store),
        systemController: controller,
        // З'єднання не відкриваємо: сервера в цих тестах немає.
        connect: (session) => RoomConnection.controller(
          serverUrl: session.serverUrl,
          token: session.token,
        ),
      ),
    );
    await account.load();
    await pairing.load();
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

  testWidgets('ПК показує код без входу, а скасування ховає його', (
    tester,
  ) async {
    server.reply = (_) =>
        FakeServer.json(201, {'code': 'K7MP4XRD', 'secret': 'pairing-secret'});
    await open(tester, controller: _FakeController());
    await tester.tap(find.text('Підключити цей ПК без входу'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Назва цього ПК'),
      'Робочий ПК',
    );
    await tester.tap(find.text('Отримати код'));
    await tester.pump();
    await tester.pump();
    expect(find.text('K7MP-4XRD'), findsOneWidget);
    expect(tester.widget<QrCodeView>(find.byType(QrCodeView)).text, 'K7MP4XRD');
    expect(find.textContaining('pairing-secret'), findsNothing);
    expect(server.requests.single.body, contains('Робочий ПК'));

    await tester.tap(find.text('Скасувати'));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Отримати код'), findsOneWidget);
    // Після скасування програма більше не питає сервер.
    expect(server.requests, hasLength(1));
  });

  testWidgets('власник бачить пристрій і лише тоді підтверджує', (
    tester,
  ) async {
    await open(tester);
    await fill(tester, 'me@example.com', 'my password');
    await tester.tap(find.text('Увійти'));
    await tester.pumpAndSettle();
    // Над кнопкою намальована кімната, тому спершу гортаємо.
    await tester.ensureVisible(find.text('Додати пристрій'));
    await tester.tap(find.text('Додати пристрій'));
    await tester.pumpAndSettle();
    // Тести йдуть на ПК, а там сканувати нічим.
    expect(find.text('Сканувати QR-код'), findsNothing);

    server.requests.clear();
    final input = find.widgetWithText(TextField, 'Код із ПК');
    await tester.enterText(input, 'K7MP');
    await tester.tap(find.text('Далі'));
    await tester.pump();
    expect(find.textContaining('Код має 8 символів'), findsOneWidget);
    expect(server.requests, isEmpty);

    server.reply = (_) =>
        FakeServer.json(200, {'name': 'Laptop', 'platform': 'windows'});
    await tester.enterText(input, 'k7mp-4xrd');
    await tester.tap(find.text('Далі'));
    await tester.pumpAndSettle();
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.text('Windows'), findsOneWidget);
    expect(server.requests.single.url.path, '/pairing/lookup');

    await tester.tap(find.text('Підтвердити'));
    await tester.pumpAndSettle();
    expect(server.requests.last.url.path, '/pairing/confirm');
    expect(
      server.requests.last.headers['authorization'],
      'Bearer secret-token',
    );
    expect(find.text('Пристрій «Laptop» додано'), findsOneWidget);
  });

  testWidgets('неправильний код пояснюється українською', (tester) async {
    await open(tester);
    await fill(tester, 'me@example.com', 'my password');
    await tester.tap(find.text('Увійти'));
    await tester.pumpAndSettle();
    // Над кнопкою намальована кімната, тому спершу гортаємо.
    await tester.ensureVisible(find.text('Додати пристрій'));
    await tester.tap(find.text('Додати пристрій'));
    await tester.pumpAndSettle();
    server.reply = (_) => FakeServer.json(404, {'error': 'pairing_not_found'});
    await tester.enterText(
      find.widgetWithText(TextField, 'Код із ПК'),
      'K7MP4XRD',
    );
    await tester.tap(find.text('Далі'));
    await tester.pumpAndSettle();
    expect(
      find.text('Помилка: код неправильний або вже не діє'),
      findsOneWidget,
    );
    expect(find.text('Підтвердити'), findsNothing);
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

  testWidgets('адресу сервера можна змінити без виходу', (tester) async {
    const newUrl = 'http://192.168.0.20:3000';
    server.reply = (request) => request.url.host == '192.168.0.20'
        ? FakeServer.json(200, {'status': 'ok'})
        : throw http.ClientException('offline');
    await open(
      tester,
      saved: {'email': 'me@example.com', 'token': 'saved-token'},
    );
    Future<void> change(String url) async {
      await tester.enterText(find.byType(TextField), url);
      await tester.tap(find.text('Зберегти'));
      await tester.pumpAndSettle();
    }

    expect(find.text('http://192.168.0.10:3000'), findsOneWidget);
    await tester.tap(find.text('Змінити адресу сервера'));
    await tester.pumpAndSettle();
    await change('http://example.com');
    expect(find.textContaining('потрібен https://'), findsOneWidget);
    // Там, де сервера немає, адреса не зберігається.
    await change('http://192.168.0.30:3000');
    expect(find.textContaining('Помилка: сервер недоступний'), findsOneWidget);

    await change(newUrl);
    expect(find.text('Зберегти'), findsNothing);
    expect(find.text(newUrl), findsOneWidget);
    expect(find.text('me@example.com'), findsOneWidget);
    // Перевірка адреси не надсилає токен незнайомому серверу.
    final checks = server.requests.where((r) => r.url.path == '/health');
    expect(checks, hasLength(2));
    for (final check in checks) {
      expect(check.headers, isNot(contains('authorization')));
    }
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
