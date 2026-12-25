import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import 'local_cache.dart';

/// Кеш у файлі SQLite для Windows, Linux і Android.
///
/// Помилка кешу ніколи не заважає роботі: дані є на сервері.
class SqliteCache implements LocalCache {
  SqliteCache._(this._db);

  // Коди SQLite: файл пошкоджено або це взагалі не база.
  static const _corrupt = 11;
  static const _notDatabase = 26;

  final Database _db;

  /// Відкриває файл, а якщо його немає, створює.
  static LocalCache open(String path) {
    try {
      return _open(path);
    } on SqliteException catch (error) {
      debugPrint('Кеш не відкрився: $error');
      if (error.resultCode != _corrupt && error.resultCode != _notDatabase) {
        return const NoCache();
      }
    }
    // Пошкоджену копію не лікуємо, а створюємо порожню.
    try {
      File(path).deleteSync();
      return _open(path);
    } on Exception catch (error) {
      debugPrint('Кеш не вдалося створити знову: $error');
      return const NoCache();
    }
  }

  static SqliteCache _open(String path) {
    final db = sqlite3.open(path);
    try {
      db.execute('''
        CREATE TABLE IF NOT EXISTS cache (
          name TEXT PRIMARY KEY,
          json TEXT NOT NULL
        )
      ''');
    } on SqliteException {
      db.close();
      rethrow;
    }
    return SqliteCache._(db);
  }

  @override
  String? read(String name) {
    try {
      // Знак ? — параметр запиту, як @name у SqlCommand.
      final rows = _db.select('SELECT json FROM cache WHERE name = ?', [name]);
      return rows.isEmpty ? null : rows.first['json'] as String;
    } on SqliteException catch (error) {
      debugPrint('Кеш не прочитано: $error');
      return null;
    }
  }

  @override
  void write(String name, String json) => _change(
    'INSERT INTO cache (name, json) VALUES (?, ?) '
    'ON CONFLICT (name) DO UPDATE SET json = excluded.json',
    [name, json],
  );

  @override
  void clear() => _change('DELETE FROM cache');

  void close() => _db.close();

  void _change(String sql, [List<Object?> values = const []]) {
    try {
      _db.execute(sql, values);
    } on SqliteException catch (error) {
      debugPrint('Кеш не змінено: $error');
    }
  }
}
