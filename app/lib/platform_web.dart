/// Реалізація для браузера. Підключається через platform.dart.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'device_action.dart';
import 'local_cache.dart';
import 'screen_only_controller.dart';
import 'secret_store.dart';
import 'system_controller.dart';

const isWeb = true;

bool get isAndroid => false;

bool get isScreenDevice => true;

String get platformName => 'web';

String get defaultDeviceName => 'Браузер';

/// Сторінку відкрито з самого сервера, тому його адреса — адреса сторінки.
/// Іншого сервера браузер усе одно не дістане: сервер пускає лише свою сторінку.
String? get pageServerUrl => Uri.base.origin;

/// Браузер лише показує віджети й кімнату, як телефон.
SystemController? createSystemController() => WebSystemController();

SecretStore createSecretStore() => BrowserSecretStore();

/// Сторінка й дані на одному сервері: без нього не відкриється і сторінка.
Future<LocalCache> openLocalCache() async => const NoCache();

Duration Function() createUptimeClock() {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}

/// Браузер не відкриває програм і файлів ПК, тому вибирати нічого.
Future<String?> pickLaunchPath(LaunchKind _) async => null;

Future<String?> pickPhotoPath(LaunchKind _) async => null;

Future<void> deletePhotoCopy(String path) async {}

/// Читає вибраний файл JSON, не більший за [maxBytes].
Future<Uint8List?> pickJsonFile(int maxBytes) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.json';
  final chosen = Completer<web.File?>();
  void finish(web.Event _) => chosen.complete(input.files?.item(0));
  // cancel: людина закрила вікно, нічого не вибравши.
  input
    ..addEventListener('change', finish.toJS)
    ..addEventListener('cancel', finish.toJS)
    ..click();
  final file = await chosen.future;
  if (file == null) return null;
  if (file.size > maxBytes) throw const FormatException();
  return (await file.arrayBuffer().toDart).toDart.asUint8List();
}

/// Фото з диска браузер не показує.
Widget photoImage(String path, Widget problem) => problem;

/// Браузер сам питає, куди зберегти, або кладе файл у «Завантаження».
/// Чи людина зберегла файл, сторінка не дізнається, тому повертаємо true.
Future<bool> saveFileAs(
  String name,
  Uint8List bytes, {
  required String mimeType,
  required String label,
  required String extension,
}) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..click();
  // Адресу звільняємо згодом: браузер має встигнути почати завантаження.
  Future.delayed(
    const Duration(seconds: 1),
    () => web.URL.revokeObjectURL(url),
  );
  return true;
}

/// Токен у localStorage браузера. Шифрування flutter_secure_storage
/// у браузері працює лише через HTTPS, а в локальній мережі сервер на HTTP.
/// Від інших сайтів сховище все одно закрите: кожен бачить лише своє.
class BrowserSecretStore implements SecretStore {
  @override
  Future<String?> read(String key) async =>
      web.window.localStorage.getItem(key);

  @override
  Future<void> write(String key, String value) async =>
      web.window.localStorage.setItem(key, value);

  @override
  Future<void> delete(String key) async =>
      web.window.localStorage.removeItem(key);
}
