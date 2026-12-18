import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'device_action.dart';
import 'secret_store.dart';

/// Програма або файл, які власник дозволив відкривати з пульта.
/// [path] не залишає цей ПК: мережею йдуть лише номер, вид і назва.
typedef LaunchItem = ({String id, LaunchKind kind, String name, String path});

/// Список, який власник складає на самому ПК.
class LaunchItems extends ChangeNotifier {
  LaunchItems(this._store);

  static const maxItems = 30;
  static const _storeKey = 'launchItems';

  static const photoExtensions = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'};

  /// Чи можна показати цей файл віджетом «Фото».
  static bool isPhoto(LaunchItem item) =>
      item.kind == LaunchKind.file &&
      photoExtensions.contains(item.path.split('.').last.toLowerCase());

  static const appExtensions = {'exe', 'lnk', 'desktop'};

  /// Такі «файли» насправді є програмами або командами оболонки.
  static final _forbiddenFiles = {
    ...appExtensions,
    ...'bat cmd com cpl hta jar js jse msc msi pif ps1 psm1 reg scr url vbe '
            'vbs wsf wsh appimage bash py run sh'
        .split(' '),
  };

  final SecretStore _store;

  List<LaunchItem> items = [];

  Future<void> load() async {
    try {
      final text = await _store.read(_storeKey);
      if (text == null) return;
      items = [
        for (final Object? item in jsonDecode(text) as List)
          if (item case {
            'id': final String id,
            'kind': final String kind,
            'name': final String name,
            'path': final String path,
          })
            (
              id: id,
              kind: LaunchKind.values.byName(kind),
              name: name,
              path: path,
            ),
      ];
      notifyListeners();
    } on PlatformException {
      // Сховище недоступне: список лишається порожнім.
    }
  }

  /// Повертає null у разі успіху або код помилки.
  Future<String?> add(LaunchKind kind, String path) async {
    if (items.length >= maxItems) return 'too_many_items';
    final fileName = path.split(RegExp(r'[\\/]')).last;
    final dot = fileName.lastIndexOf('.');
    final extension = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    final isAllowed = switch (kind) {
      LaunchKind.app => appExtensions.contains(extension),
      LaunchKind.file => !_forbiddenFiles.contains(extension),
    };
    if (!isAllowed) return 'file_type_forbidden';

    final name = dot > 0 ? fileName.substring(0, dot) : fileName;
    return _save([
      ...items,
      (id: const Uuid().v4(), kind: kind, name: _shorten(name), path: path),
    ]);
  }

  Future<String?> rename(String id, String name) => _save([
    for (final item in items)
      item.id == id
          ? (id: id, kind: item.kind, name: _shorten(name), path: item.path)
          : item,
  ]);

  Future<String?> remove(String id) =>
      _save([...items.where((item) => item.id != id)]);

  /// Повертає null, якщо такого запису немає або він іншого виду.
  String? findPath(LaunchKind kind, String id) {
    for (final item in items) {
      if (item.id == id && item.kind == kind) return item.path;
    }
    return null;
  }

  /// Сервер приймає назви до 50 символів.
  static String _shorten(String name) {
    final text = name.trim();
    return text.length <= 50 ? text : text.substring(0, 50).trim();
  }

  Future<String?> _save(List<LaunchItem> newItems) async {
    try {
      await _store.write(
        _storeKey,
        jsonEncode([
          for (final item in newItems)
            {
              'id': item.id,
              'kind': item.kind.name,
              'name': item.name,
              'path': item.path,
            },
        ]),
      );
    } on PlatformException {
      return 'storage_failed';
    }
    items = newItems;
    notifyListeners();
    return null;
  }
}
