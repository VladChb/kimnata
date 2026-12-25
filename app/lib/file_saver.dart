import 'dart:typed_data';

import 'platform.dart';

/// Вид файлу для вікна збереження.
typedef FileKind = ({String mimeType, String label, String extension});

const csvFile = (mimeType: 'text/csv', label: 'Таблиця CSV', extension: 'csv');
const pngFile = (mimeType: 'image/png', label: 'Малюнок PNG', extension: 'png');

Future<bool> saveCsvFile(String name, Uint8List bytes) =>
    saveFile(name, bytes, csvFile);

Future<bool> savePngFile(String name, Uint8List bytes) =>
    saveFile(name, bytes, pngFile);

/// Питає, куди зберегти файл, і записує його. У браузері файл
/// завантажується. Повертає false, якщо людина передумала.
Future<bool> saveFile(String name, Uint8List bytes, FileKind kind) =>
    saveFileAs(
      name,
      bytes,
      mimeType: kind.mimeType,
      label: kind.label,
      extension: kind.extension,
    );
