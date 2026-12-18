/// Повертає код підключення у вигляді `K7MP4XRD` або null, якщо це не він.
///
/// Підходить і для введеного тексту, і для вмісту QR-коду.
String? parsePairingCode(String text) {
  final code = text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  return _pattern.hasMatch(code) ? code : null;
}

// Той самий набір символів, що й на сервері: без схожих 0 O 1 I L.
final _pattern = RegExp(r'^[A-HJKMNP-Z2-9]{8}$');
