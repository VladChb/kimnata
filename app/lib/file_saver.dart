import 'dart:typed_data';

import 'platform.dart';
import 'template_file.dart';

/// Вид файлу для вікна збереження.
typedef FileKind = ({String mimeType, String label, String extension});

const csvFile = (mimeType: 'text/csv', label: 'Таблиця CSV', extension: 'csv');
const pngFile = (mimeType: 'image/png', label: 'Малюнок PNG', extension: 'png');

const jsonFile = (
  mimeType: 'application/json',
  label: 'Шаблон Кімнати',
  extension: 'json',
);

Future<bool> saveJsonFile(String name, Uint8List bytes) =>
    saveFile(name, bytes, jsonFile);

/// Дає вибрати файл шаблону. Повертає null, якщо людина передумала.
/// Кидає FormatException, якщо файл завеликий.
Future<Uint8List?> pickTemplateFile() => pickJsonFile(TemplateFile.maxBytes);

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
