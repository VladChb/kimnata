/// Копія шаблонів і вікторин на цьому пристрої.
///
/// Потрібна лише для показу, коли сервер недоступний. Головні дані завжди
/// на сервері, тому копію можна будь-коли видалити без втрат.
abstract interface class LocalCache {
  /// Повертає збережений JSON або null, якщо копії немає.
  String? read(String name);

  void write(String name, String json);

  /// Викликаємо під час входу й виходу, щоб інша людина
  /// на цьому пристрої не побачила чужих даних.
  void clear();
}

/// Для браузера: за специфікацією він працює без офлайн-режиму.
class NoCache implements LocalCache {
  const NoCache();

  @override
  String? read(String name) => null;

  @override
  void write(String name, String json) {}

  @override
  void clear() {}
}
