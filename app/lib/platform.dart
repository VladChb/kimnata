/// Усе, що залежить від платформи: системні дії, файли, сховище.
///
/// Для Windows, Linux і Android Dart бере platform_io.dart, де є dart:io.
/// У браузері dart:io немає, тому там береться platform_web.dart.
/// Вибір відбувається під час збірки, як `#if` у C#. Обидва файли мають
/// однакові назви функцій, тож решта коду не знає, де саме він працює.
library;

export 'platform_io.dart' if (dart.library.js_interop) 'platform_web.dart';
