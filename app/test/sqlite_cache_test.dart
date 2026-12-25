import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kimnata/account.dart';
import 'package:kimnata/api_client.dart';
import 'package:kimnata/local_cache.dart';
import 'package:kimnata/sqlite_cache.dart';

import 'fakes.dart';

const url = 'http://pc:3000';

void main() {
  group('файл SQLite', () {
    late Directory folder;
    late String path;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('kimnata_cache');
      path = '${folder.path}/cache.db';
      addTearDown(() => folder.deleteSync(recursive: true));
    });

    // Файл треба закрити, інакше Windows не дасть його видалити.
    SqliteCache open() {
      final cache = SqliteCache.open(path) as SqliteCache;
      addTearDown(cache.close);
      return cache;
    }

    test('копія лишається після перезапуску, новий запис замінює старий', () {
      SqliteCache.open(path) as SqliteCache
        ..write('templates', '"старе"')
        ..write('templates', '"нове"')
        ..write('quizzes', '"вікторини"')
        ..close();

      final cache = open();
      expect(cache.read('templates'), '"нове"');
      expect(cache.read('quizzes'), '"вікторини"');
      expect(cache.read('unknown'), isNull);
    });

    test('очищення стирає все', () {
      final cache = open()..write('templates', '1');
      cache.clear();
      expect(cache.read('templates'), isNull);
    });

    test('пошкоджений файл замінюється порожнім кешем', () {
      File(path).writeAsStringSync('це не база даних ' * 100);
      final cache = open();
      expect(cache.read('templates'), isNull);
      cache.write('templates', '1');
      expect(cache.read('templates'), '1');
    });

    test('без доступу до файлу застосунок працює без кешу', () {
      expect(SqliteCache.open('${folder.path}/no/cache.db'), isA<NoCache>());
    });
  });

  group('списки', () {
    late FakeServer server;
    setUp(() => server = FakeServer());

    test('кожне завантаження оновлює копію, а помилка її не чіпає', () async {
      expect(server.api.cachedTemplates(), isNull);
      server.reply = (_) => FakeServer.json(200, {
        'templates': [
          {
            'id': 't1',
            'name': 'Вечір',
            'offlinePolicy': 'skip',
            'actions': <Object>[],
          },
        ],
      });
      await server.api.listTemplates(url, 'token');
      expect(server.api.cachedTemplates()!.single.name, 'Вечір');

      server.reply = (_) => throw http.ClientException('offline');
      await expectLater(
        server.api.listTemplates(url, 'token'),
        throwsA(isA<ApiException>()),
      );
      expect(server.api.cachedTemplates()!.single.name, 'Вечір');
    });

    test('зіпсований вміст копії не ламає застосунок', () {
      server.cache.values['quizzes'] = '{обірвано';
      expect(server.api.cachedQuizzes(), isNull);
    });
  });

  group('чужі дані', () {
    late FakeServer server;
    late Account account;
    setUp(() {
      server = FakeServer();
      account = Account(api: server.api, store: FakeSecretStore());
    });

    test('вихід і новий вхід стирають копію', () async {
      server.cache.values['quizzes'] = '1';
      await account.login(url, 'me@example.com', 'password');
      expect(server.cache.values, isEmpty);

      server.cache.values['quizzes'] = '1';
      await account.logout();
      expect(server.cache.values, isEmpty);
    });

    test('скасований токен стирає копію, а відсутність мережі ні', () async {
      final saved = {'serverUrl': url, 'email': 'me@example.com', 'token': 't'};
      server.cache.values['quizzes'] = '1';

      server.reply = (_) => throw http.ClientException('offline');
      await Account(api: server.api, store: FakeSecretStore({...saved})).load();
      expect(server.cache.values, isNotEmpty);

      server.reply = (_) => FakeServer.json(401, {'error': 'unauthorized'});
      await Account(api: server.api, store: FakeSecretStore({...saved})).load();
      expect(server.cache.values, isEmpty);
    });
  });
}
