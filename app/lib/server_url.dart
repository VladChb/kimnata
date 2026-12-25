const serverUrlExample = 'http://192.168.0.10:3000';

const serverUrlHint =
    'Адреса має вигляд http://192.168.0.10:3000. '
    'Для сервера в інтернеті потрібен https://';

/// Повертає адресу у вигляді `http://адреса:порт` або null, якщо вона не підходить.
///
/// Через HTTP пароль іде мережею відкрито, тому дозволяємо його лише
/// для локальної мережі. Для інтернету потрібен HTTPS.
String? parseServerUrl(String text) {
  final url = Uri.tryParse(text.trim());
  if (url == null || url.host.isEmpty) return null;
  if (url.scheme == 'https') return url.origin;
  if (url.scheme == 'http' && _isLocalHost(url.host)) return url.origin;
  return null;
}

bool _isLocalHost(String host) {
  if (host == 'localhost') return true;
  final parts = host.split('.').map(int.tryParse).toList();
  if (parts.length != 4) return false;
  return switch (parts) {
    // Діапазони, зарезервовані для локальних мереж.
    [127 || 10, int _, int _, int _] => true,
    [192, 168, int _, int _] => true,
    [172, final int second, int _, int _] => second >= 16 && second <= 31,
    _ => false,
  };
}

/// Сторінка учасника. З кодом — адреса для QR, без коду — щоб ввести вручну.
String guestPageUrl(String serverUrl, [String? code]) {
  final origin = Uri.parse(serverUrl).origin;
  return code == null ? origin : '$origin/?code=$code';
}

/// Дві групи цифр легше прочитати й продиктувати.
String roomCodeText(String code) =>
    '${code.substring(0, 3)} ${code.substring(3)}';

/// Таку адресу відкриє лише сам цей пристрій, а не телефони учасників.
bool isThisDeviceOnly(String serverUrl) {
  final host = Uri.parse(serverUrl).host;
  return host == 'localhost' || host.startsWith('127.');
}

const thisDeviceOnlyHint =
    'Адресу сервера localhost відкриє лише цей пристрій. Щоб зайшли інші, '
    'підключіться за адресою в мережі, наприклад http://192.168.0.10:3000.';
