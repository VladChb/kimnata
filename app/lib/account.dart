import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'secret_store.dart';

typedef Session = ({String serverUrl, String token, String email});

/// Знає, чи увійшов власник, і пам'ятає вхід між запусками.
class Account extends ChangeNotifier {
  Account({required this._api, required this._store});

  final ApiClient _api;
  final SecretStore _store;

  /// true, доки читаємо збережений вхід під час запуску.
  bool isLoading = true;

  /// null означає, що ніхто не увійшов.
  Session? session;

  /// Остання адреса сервера, щоб не вводити її знову.
  String? lastServerUrl;

  Future<void> load() async {
    final saved = await _readSaved();
    if (saved != null) {
      try {
        await _api.checkToken(saved.serverUrl, saved.token);
        session = saved;
      } on ApiException catch (error) {
        if (error.code == 'unauthorized') {
          await _forget();
        } else {
          // Сервер тимчасово недоступний — це не привід виходити.
          session = saved;
        }
      }
    }
    isLoading = false;
    notifyListeners();
  }

  Future<void> login(String serverUrl, String email, String password) async =>
      _open(serverUrl, await _api.login(serverUrl, email, password));

  Future<void> register(
    String serverUrl,
    String email,
    String password,
  ) async => _open(serverUrl, await _api.register(serverUrl, email, password));

  Future<void> logout() async {
    final current = session;
    if (current == null) return;
    await _forget();
    session = null;
    notifyListeners();
    try {
      await _api.logout(current.serverUrl, current.token);
    } on ApiException {
      // Без мережі токен лишиться на сервері, доки не завершиться його строк.
    }
  }

  Future<void> _open(String serverUrl, LoginResult result) async {
    try {
      await _store.write('serverUrl', serverUrl);
      await _store.write('email', result.email);
      await _store.write('token', result.token);
    } on PlatformException {
      throw const ApiException('storage_failed');
    }
    lastServerUrl = serverUrl;
    session = (serverUrl: serverUrl, token: result.token, email: result.email);
    notifyListeners();
  }

  Future<Session?> _readSaved() async {
    try {
      final serverUrl = lastServerUrl = await _store.read('serverUrl');
      final email = await _store.read('email');
      final token = await _store.read('token');
      if (serverUrl == null || email == null || token == null) return null;
      return (serverUrl: serverUrl, token: token, email: email);
    } on PlatformException {
      // Сховище пошкоджене або недоступне: просимо увійти знову.
      return null;
    }
  }

  Future<void> _forget() async {
    try {
      await _store.delete('token');
      await _store.delete('email');
    } on PlatformException catch (error) {
      debugPrint('Не вдалося очистити сховище: ${error.code}');
    }
  }
}
