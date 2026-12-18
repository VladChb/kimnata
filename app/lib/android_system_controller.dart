import 'package:flutter/services.dart';

import 'device_action.dart';
import 'system_controller.dart';

/// Телефон або планшет у ролі екрана: показує віджети, а команди ПК
/// відхиляє.
class AndroidSystemController implements SystemController {
  // Канал до коду Kotlin у MainActivity.kt.
  static const _channel = MethodChannel('kimnata/screen');

  static const _notSupported = SystemActionException('not_supported');

  /// Екран, що згас, розірвав би з'єднання, тому не даємо йому гаснути.
  static Future<void> keepOn(bool isOn) =>
      _channel.invokeMethod<void>('keepOn', isOn);

  @override
  Future<void> showScreen(bool isFull) => SystemChrome.setEnabledSystemUIMode(
    // Ховає панелі Android; вони з'являються після проведення пальцем.
    isFull ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
  );

  @override
  Future<Sound?> readSound() async => null;

  @override
  Future<void> openUrl(Uri url) async => throw _notSupported;

  @override
  Future<void> launch(LaunchKind kind, String path) async =>
      throw _notSupported;

  @override
  Future<void> controlSlides(SlideCommand command) async => throw _notSupported;

  @override
  Future<void> controlMedia(MediaCommand command) async => throw _notSupported;

  @override
  Future<void> setVolume(int level) async => throw _notSupported;

  @override
  Future<void> setMuted(bool isMuted) async => throw _notSupported;

  @override
  Future<void> controlPower(PowerCommand command) async => throw _notSupported;
}
