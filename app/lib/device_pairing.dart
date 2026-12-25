import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'secret_store.dart';

/// Дані цього ПК після підключення. Ключ замінює йому вхід із паролем.
typedef PairedDevice = ({String serverUrl, String id, String name, String key});

/// Підключає цей ПК до облікового запису власника за одноразовим кодом.
class DevicePairing extends ChangeNotifier {
  DevicePairing({
    required this._api,
    required this._store,
    this._pollInterval = const Duration(seconds: 3),
  });

  final ApiClient _api;
  final SecretStore _store;
  final Duration _pollInterval;

  /// true, доки читаємо збережений ключ під час запуску.
  bool isLoading = true;

  /// null означає, що цей ПК ще не підключено.
  PairedDevice? device;

  /// Код, який власник має ввести на своєму телефоні.
  String? code;

  /// true, доки сервер створює код.
  bool isStarting = false;

  /// Код останньої помилки для errorText().
  String? error;

  // Номер спроби. Нова спроба або скасування змінює його,
  // і попередній цикл очікування зупиняється.
  int _attempt = 0;

  Future<void> load() async {
    try {
      final serverUrl = await _store.read('deviceServerUrl');
      final id = await _store.read('deviceId');
      final name = await _store.read('deviceName');
      final key = await _store.read('deviceKey');
      if (serverUrl != null && id != null && name != null && key != null) {
        device = (serverUrl: serverUrl, id: id, name: name, key: key);
      }
    } on PlatformException {
      // Сховище недоступне: ПК доведеться підключити знову.
    }
    isLoading = false;
    notifyListeners();
  }

  /// Отримує код і чекає, доки власник його підтвердить.
  Future<void> start(String serverUrl, String name, String platform) async {
    final attempt = ++_attempt;
    _show(isStarting: true);
    try {
      final started = await _api.startPairing(serverUrl, name, platform);
      if (attempt != _attempt) return;
      _show(code: started.code);

      while (true) {
        await Future<void>.delayed(_pollInterval);
        if (attempt != _attempt) return;
        final claimed = await _claim(serverUrl, started.secret);
        if (claimed == null) continue;
        await _save((
          serverUrl: serverUrl,
          id: claimed.id,
          name: name,
          key: claimed.key,
        ));
        return;
      }
    } on ApiException catch (exception) {
      if (attempt == _attempt) _show(error: exception.code);
    }
  }

  void cancel() {
    _attempt++;
    _show();
  }

  /// Власник перейменував цей ПК на телефоні.
  Future<void> updateName(String name) async {
    final current = device;
    if (current == null || current.name == name) return;
    device = (
      serverUrl: current.serverUrl,
      id: current.id,
      name: name,
      key: current.key,
    );
    notifyListeners();
    try {
      await _store.write('deviceName', name);
    } on PlatformException {
      // Не страшно: сервер надсилає назву після кожного підключення.
    }
  }

  /// Той самий сервер отримав нову адресу. Ключ пристрою лишається чинним.
  Future<void> changeServer(String serverUrl) async {
    final current = device;
    if (current == null) return;
    try {
      await _store.write('deviceServerUrl', serverUrl);
    } on PlatformException {
      throw const ApiException('storage_failed');
    }
    device = (
      serverUrl: serverUrl,
      id: current.id,
      name: current.name,
      key: current.key,
    );
    notifyListeners();
  }

  /// Забуває ключ на цьому ПК, щоб підключити його знову.
  Future<void> forget() async {
    try {
      await _store.delete('deviceKey');
    } on PlatformException {
      return _show(error: 'storage_failed');
    }
    device = null;
    _show();
  }

  /// null означає, що власник ще не підтвердив код.
  Future<ClaimedDevice?> _claim(String serverUrl, String secret) async {
    try {
      return await _api.claimDevice(serverUrl, secret);
    } on ApiException catch (exception) {
      // Мережа зникла ненадовго: код ще діє, тому питаємо далі.
      if (exception.code == 'server_unavailable') return null;
      rethrow;
    }
  }

  Future<void> _save(PairedDevice paired) async {
    _attempt++;
    try {
      await _store.write('deviceServerUrl', paired.serverUrl);
      await _store.write('deviceId', paired.id);
      await _store.write('deviceName', paired.name);
      await _store.write('deviceKey', paired.key);
    } on PlatformException {
      return _show(error: 'storage_failed');
    }
    device = paired;
    _show();
  }

  void _show({String? code, String? error, bool isStarting = false}) {
    this.isStarting = isStarting;
    this.code = code;
    this.error = error;
    notifyListeners();
  }
}
