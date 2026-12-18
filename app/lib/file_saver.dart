import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

// Канал до коду Kotlin у MainActivity.kt.
const _channel = MethodChannel('kimnata/files');

/// Питає, куди зберегти таблицю, і записує її.
/// Повертає false, якщо людина передумала.
Future<bool> saveCsvFile(String name, Uint8List bytes) async {
  // Пакет file_selector не має вікна збереження для Android.
  if (Platform.isAndroid) {
    final isSaved = await _channel.invokeMethod<bool>('saveCsv', {
      'name': name,
      'bytes': bytes,
    });
    return isSaved ?? false;
  }
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Таблиця CSV', extensions: ['csv']),
    ],
  );
  if (location == null) return false;
  await File(location.path).writeAsBytes(bytes);
  return true;
}
