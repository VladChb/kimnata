import 'dart:io';

/// Час від увімкнення ПК. На відміну від Stopwatch, у Linux він
/// враховує і час, поки ПК спав.
Duration readLinuxUptime() =>
    parseUptime(File('/proc/uptime').readAsStringSync());

/// Файл має вигляд «12345.67 45678.90», перше число — секунди.
Duration parseUptime(String text) {
  final seconds = double.parse(text.split(' ').first);
  return Duration(milliseconds: (seconds * 1000).round());
}
