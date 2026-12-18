import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Сховище для токена. Інтерфейс дозволяє замінити його в тестах.
abstract interface class SecretStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// Зберігає дані зашифрованими засобами операційної системи.
class SystemSecretStore implements SecretStore {
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
