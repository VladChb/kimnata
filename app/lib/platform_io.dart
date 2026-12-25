/// Реалізація для Windows, Linux і Android. Підключається через platform.dart.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'android_system_controller.dart';
import 'device_action.dart';
import 'launch_items.dart';
import 'linux_system_controller.dart';
import 'linux_uptime.dart';
import 'local_cache.dart';
import 'secret_store.dart';
import 'sqlite_cache.dart';
import 'system_controller.dart';
import 'windows_system_controller.dart';

const isWeb = false;

bool get isAndroid => Platform.isAndroid;

/// Пристрій лише показує віджети й кімнату, без команд ПК.
bool get isScreenDevice => Platform.isAndroid;

/// Назва для сервера: windows, linux або android. У Dart і на сервері вони однакові.
String get platformName => Platform.operatingSystem;

/// Назва, яку пропонуємо, коли пристрій підключається вперше.
String get defaultDeviceName => isAndroid ? 'Телефон' : Platform.localHostname;

/// Застосунок не знає адреси сервера наперед, її вводить людина.
String? get pageServerUrl => null;

/// Вибирає реалізацію для поточної ОС. Android лише показує віджети.
SystemController? createSystemController() {
  if (Platform.isWindows) return WindowsSystemController();
  if (Platform.isLinux) return LinuxSystemController();
  if (Platform.isAndroid) return AndroidSystemController();
  return null;
}

/// Зберігає дані зашифрованими засобами операційної системи.
SecretStore createSecretStore() => SystemSecretStore();

/// Відкриває кеш у папці застосунку. Без кешу програма теж працює.
Future<LocalCache> openLocalCache() async {
  try {
    final support = await getApplicationSupportDirectory();
    return SqliteCache.open('${support.path}/cache.db');
  } on Exception catch (error) {
    debugPrint('Папка для кешу недоступна: $error');
    return const NoCache();
  }
}

/// Час від запуску для перевірки строку команд.
Duration Function() createUptimeClock() {
  // У Linux Stopwatch стоїть, поки ПК спить, і після пробудження
  // прострочена команда здавалася б свіжою.
  if (Platform.isLinux) return readLinuxUptime;
  // Не годинник ПК: той може відставати або змінитися під час роботи.
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}

/// Показує системне вікно вибору. Повертає null, якщо людина передумала.
Future<String?> pickLaunchPath(LaunchKind kind) async {
  final file = await switch (kind) {
    LaunchKind.file => openFile(),
    LaunchKind.app => openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Програми',
          extensions: LaunchItems.appExtensions.toList(),
        ),
      ],
      // Тут Ubuntu зберігає ярлики встановлених програм.
      initialDirectory: Platform.isLinux ? '/usr/share/applications' : null,
    ),
  };
  return file?.path;
}

/// Читає вибраний файл JSON, не більший за [maxBytes].
Future<Uint8List?> pickJsonFile(int maxBytes) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Шаблон Кімнати',
        extensions: ['json'],
        // Частина програм на Android не знає типу JSON.
        mimeTypes: [
          'application/json',
          'text/plain',
          'application/octet-stream',
        ],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > maxBytes) throw const FormatException();
  return file.readAsBytes();
}

/// Вибирає фото на телефоні. Android дає лише тимчасову копію,
/// тому переносимо її в папку застосунку.
Future<String?> pickPhotoPath(LaunchKind _) async {
  final photo = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: 'Фото',
        extensions: LaunchItems.photoExtensions.toList(),
        mimeTypes: const ['image/*'],
      ),
    ],
  );
  if (photo == null) return null;
  final support = await getApplicationSupportDirectory();
  // Окрема папка, щоб фото з однаковими назвами не замінили одне одне.
  final folder = Directory('${support.path}/photos/${const Uuid().v4()}');
  await folder.create(recursive: true);
  final path = '${folder.path}/${photo.name}';
  await photo.saveTo(path);
  return path;
}

/// Видаляє нашу копію фото. Файли на ПК не чіпаємо.
Future<void> deletePhotoCopy(String path) async {
  try {
    await File(path).parent.delete(recursive: true);
  } on FileSystemException {
    // Копії вже немає.
  }
}

/// Фото з диска цього пристрою. [problem] показуємо, якщо відкрити не вдалося.
Widget photoImage(String path, Widget problem) => Image.file(
  File(path),
  fit: BoxFit.contain,
  errorBuilder: (_, _, _) => problem,
);

// Канал до коду Kotlin у MainActivity.kt.
const _files = MethodChannel('kimnata/files');

/// Питає, куди зберегти файл, і записує його.
/// Повертає false, якщо людина передумала.
Future<bool> saveFileAs(
  String name,
  Uint8List bytes, {
  required String mimeType,
  required String label,
  required String extension,
}) async {
  // Пакет file_selector не має вікна збереження для Android.
  if (Platform.isAndroid) {
    final isSaved = await _files.invokeMethod<bool>('saveFile', {
      'name': name,
      'bytes': bytes,
      'mimeType': mimeType,
    });
    return isSaved ?? false;
  }
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: [
      XTypeGroup(label: label, extensions: [extension]),
    ],
  );
  if (location == null) return false;
  await File(location.path).writeAsBytes(bytes);
  return true;
}
