import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/device_pairing.dart';

import 'fakes.dart';

const url = 'http://192.168.0.10:3000';

void main() {
  late FakeServer server;
  late FakeSecretStore store;
  late DevicePairing pairing;

  /// Відповіді на /pairing/claim по черзі.
  late List<http.Response Function()> claims;

  http.Response pending() => FakeServer.json(202, {'status': 'pending'});
  http.Response approved() => FakeServer.json(200, {
    'status': 'approved',
    'deviceId': 'device-1',
    'deviceKey': 'device-key',
  });

  setUp(() {
    server = FakeServer();
    store = FakeSecretStore();
    claims = [];
    server.reply = (request) => switch (request.url.path) {
      '/pairing/start' => FakeServer.json(201, {
        'code': 'K7MP4XRD',
        'secret': 'pairing-secret',
      }),
      _ => claims.removeAt(0)(),
    };
    pairing = DevicePairing(
      api: server.api,
      store: store,
      pollInterval: const Duration(milliseconds: 1),
    );
  });

  test('після підтвердження ключ зберігається', () async {
    final codes = <String?>[];
    pairing.addListener(() => codes.add(pairing.code));
    claims = [pending, pending, approved];
    await pairing.start(url, 'Laptop', 'windows');

    expect(codes, contains('K7MP4XRD'));
    expect(pairing.code, isNull);
    expect(pairing.device?.key, 'device-key');
    expect(store.values, {
      'deviceServerUrl': url,
      'deviceId': 'device-1',
      'deviceName': 'Laptop',
      'deviceKey': 'device-key',
    });
  });

  test('після перезапуску код більше не потрібен', () async {
    claims = [approved];
    await pairing.start(url, 'Laptop', 'windows');
    final restarted = DevicePairing(api: server.api, store: store);
    await restarted.load();
    expect(restarted.isLoading, isFalse);
    expect(restarted.device, pairing.device);
  });

  test('коротке зникнення мережі не перериває підключення', () async {
    claims = [() => throw http.ClientException('offline'), approved];
    await pairing.start(url, 'Laptop', 'windows');
    expect(pairing.device, isNotNull);
  });

  test('прострочений код показує помилку', () async {
    claims = [
      pending,
      () => FakeServer.json(404, {'error': 'pairing_not_found'}),
    ];
    await pairing.start(url, 'Laptop', 'windows');
    expect(pairing.error, 'pairing_not_found');
    expect(pairing.code, isNull);
    expect(pairing.device, isNull);
  });

  test('скасування зупиняє очікування', () async {
    claims = [approved];
    pairing.addListener(() {
      if (pairing.code != null) pairing.cancel();
    });
    await pairing.start(url, 'Laptop', 'windows');
    expect(pairing.device, isNull);
    expect(server.requests.last.url.path, '/pairing/start');
  });

  test('якщо ключ не зберігся, ПК не вважається підключеним', () async {
    claims = [approved];
    store.fail = true;
    await pairing.start(url, 'Laptop', 'windows');
    expect(pairing.error, 'storage_failed');
    expect(pairing.device, isNull);
  });

  test('нова назва зберігається, а ключ не змінюється', () async {
    claims = [approved];
    await pairing.start(url, 'Laptop', 'windows');
    await pairing.updateName('Домашній ПК');
    expect(pairing.device?.name, 'Домашній ПК');
    expect(pairing.device?.key, 'device-key');
    expect(store.values['deviceName'], 'Домашній ПК');
  });

  test('нова адреса сервера зберігається, а ключ не змінюється', () async {
    await pairing.changeServer('http://192.168.0.20:3000');
    expect(store.values, isEmpty);
    claims = [approved];
    await pairing.start(url, 'Laptop', 'windows');
    await pairing.changeServer('http://192.168.0.20:3000');
    expect(pairing.device?.serverUrl, 'http://192.168.0.20:3000');
    expect(pairing.device?.key, 'device-key');
    expect(store.values['deviceServerUrl'], 'http://192.168.0.20:3000');
  });

  test('ПК можна підключити знову', () async {
    claims = [approved];
    await pairing.start(url, 'Laptop', 'windows');
    await pairing.forget();
    expect(pairing.device, isNull);
    expect(store.values.containsKey('deviceKey'), isFalse);
  });
}
