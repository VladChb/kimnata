import 'device_action.dart';
import 'system_controller.dart';

/// Пристрій, який лише показує віджети й кімнату: телефон, планшет або
/// браузер. Команди ПК він відхиляє, і пульт їх для нього не показує.
abstract class ScreenOnlyController implements SystemController {
  static const _notSupported = SystemActionException('not_supported');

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

/// Вкладка браузера як екран. Розгорнути її на весь екран сторінка сама
/// не може: браузер дозволяє це лише після натискання людини.
/// Тому віджет просто займає всю вкладку.
class WebSystemController extends ScreenOnlyController {
  @override
  Future<void> showScreen(bool isFull) async {}
}
