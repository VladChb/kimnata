import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/account.dart';
import 'package:kimnata/api_client.dart';

import 'fakes.dart';

const url = 'http://192.168.0.10:3000';

Map<String, String> savedSession() => {
  'serverUrl': url,
  'email': 'me@example.com',
  'token': 'saved-token',
};

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Matcher failsWith(String code) =>
      throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

  test('після входу сеанс зберігається, а пароль ні', () async {
    final store = FakeSecretStore();
    final account = Account(api: server.api, store: store);
    await account.login(url, 'me@example.com', 'my password');

    expect(server.requests.single.url.toString(), '$url/auth/login');
    expect(account.session?.token, 'secret-token');
    expect(store.values['token'], 'secret-token');
    expect(store.values.values, isNot(contains('my password')));
  });

  test('збережений вхід відновлюється після перезапуску', () async {
    final account = Account(
      api: server.api,
      store: FakeSecretStore(savedSession()),
    );
    await account.load();
    expect(account.isLoading, isFalse);
    expect(account.session?.email, 'me@example.com');
    expect(
      server.requests.single.headers['authorization'],
      'Bearer saved-token',
    );
  });

  test('скасований токен забувається, а адреса сервера лишається', () async {
    server.reply = (_) => FakeServer.json(401, {'error': 'unauthorized'});
    final store = FakeSecretStore(savedSession());
    final account = Account(api: server.api, store: store);
    await account.load();
    expect(account.session, isNull);
    expect(store.values, {'serverUrl': url});
    expect(account.lastServerUrl, url);
  });

  test('без мережі вхід не губиться', () async {
    server.reply = (_) => throw http.ClientException('offline');
    final account = Account(
      api: server.api,
      store: FakeSecretStore(savedSession()),
    );
    await account.load();
    expect(account.session, isNotNull);
  });

  test('нова адреса сервера не потребує нового входу', () async {
    final store = FakeSecretStore(savedSession());
    final account = Account(api: server.api, store: store);
    await account.load();
    await account.changeServer('http://192.168.0.20:3000');
    expect(account.session?.serverUrl, 'http://192.168.0.20:3000');
    expect(account.session?.token, 'saved-token');
    expect(store.values['serverUrl'], 'http://192.168.0.20:3000');
    expect(store.values['token'], 'saved-token');
  });

  test('вихід прибирає токен навіть без мережі', () async {
    final store = FakeSecretStore(savedSession());
    final account = Account(api: server.api, store: store);
    await account.load();
    server.reply = (_) => throw http.ClientException('offline');
    await account.logout();
    expect(account.session, isNull);
    expect(store.values.containsKey('token'), isFalse);
    expect(server.requests.last.url.path, '/auth/logout');
  });

  test('помилки сервера, мережі та сховища мають зрозумілі коди', () async {
    final store = FakeSecretStore();
    final account = Account(api: server.api, store: store);

    server.reply = (_) => FakeServer.json(409, {'error': 'email_taken'});
    await expectLater(
      account.register(url, 'a@b.c', 'password'),
      failsWith('email_taken'),
    );
    server.reply = (_) => http.Response(
      '<html>чужий сайт</html>',
      502,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
    await expectLater(
      account.login(url, 'a@b.c', 'password'),
      failsWith('internal_error'),
    );
    server.reply = (_) => throw http.ClientException('offline');
    await expectLater(
      account.login(url, 'a@b.c', 'password'),
      failsWith('server_unavailable'),
    );
    server.reply = FakeServer().reply;
    store.fail = true;
    await expectLater(
      account.login(url, 'a@b.c', 'password'),
      failsWith('storage_failed'),
    );
    expect(account.session, isNull);
  });

  test('пошкоджене сховище не заважає запуску', () async {
    final account = Account(
      api: server.api,
      store: FakeSecretStore(savedSession())..fail = true,
    );
    await account.load();
    expect(account.isLoading, isFalse);
    expect(account.session, isNull);
  });
}
