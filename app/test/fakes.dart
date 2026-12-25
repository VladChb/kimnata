import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kimnata/api_client.dart';
import 'package:kimnata/local_cache.dart';
import 'package:kimnata/secret_store.dart';

/// Зберігає дані в пам'яті замість системного сховища.
class FakeSecretStore implements SecretStore {
  FakeSecretStore([Map<String, String>? values]) : values = values ?? {};

  final Map<String, String> values;
  bool fail = false;

  void _check() {
    if (fail) throw PlatformException(code: 'broken');
  }

  @override
  Future<String?> read(String key) async {
    _check();
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    values.remove(key);
  }
}

/// Кеш у пам'яті замість файлу SQLite.
class FakeCache implements LocalCache {
  final values = <String, String>{};

  @override
  String? read(String name) => values[name];

  @override
  void write(String name, String json) => values[name] = json;

  @override
  void clear() => values.clear();
}

/// Відповідає замість сервера й запам'ятовує запити.
class FakeServer {
  final cache = FakeCache();
  final requests = <http.Request>[];
  http.Response Function(http.Request request) reply = (_) => json(200, {
    'token': 'secret-token',
    'user': {'email': 'me@example.com'},
  });

  late final api = ApiClient(
    MockClient((request) async {
      requests.add(request);
      return reply(request);
    }),
    cache,
  );

  static http.Response json(int status, Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);
}
