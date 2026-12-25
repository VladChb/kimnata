import 'package:flutter/services.dart';

import 'screen_only_controller.dart';

/// Телефон або планшет у ролі екрана: показує віджети, а команди ПК
/// відхиляє.
class AndroidSystemController extends ScreenOnlyController {
  // Канал до коду Kotlin у MainActivity.kt.
  static const _channel = MethodChannel('kimnata/screen');

  /// Екран, що згас, розірвав би з'єднання, тому не даємо йому гаснути.
  static Future<void> keepOn(bool isOn) =>
      _channel.invokeMethod<void>('keepOn', isOn);

  @override
  Future<void> showScreen(bool isFull) => SystemChrome.setEnabledSystemUIMode(
    // Ховає панелі Android; вони з'являються після проведення пальцем.
    isFull ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
  );
}
