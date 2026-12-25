import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/android_system_controller.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/screen_only_controller.dart';
import 'package:kimnata/system_controller.dart';

void main() {
  // Телефон і браузер лише показують віджети. Навіть якщо команда ПК
  // якось до них дійде, вони мають відмовитися, а не щось виконати.
  for (final (name, controller) in [
    ('телефон', AndroidSystemController()),
    ('браузер', WebSystemController()),
  ]) {
    test('$name відхиляє команди ПК', () async {
      final commands = <Future<void> Function()>[
        () => controller.openUrl(Uri.parse('https://example.com')),
        () => controller.launch(LaunchKind.app, 'C:/app.exe'),
        () => controller.controlSlides(SlideCommand.next),
        () => controller.controlMedia(MediaCommand.playPause),
        () => controller.setVolume(50),
        () => controller.setMuted(true),
        () => controller.controlPower(PowerCommand.shutdown),
      ];
      for (final command in commands) {
        await expectLater(
          command(),
          throwsA(
            isA<SystemActionException>().having(
              (error) => error.message,
              'message',
              'not_supported',
            ),
          ),
        );
      }
      expect(await controller.readSound(), isNull);
    });
  }
}
