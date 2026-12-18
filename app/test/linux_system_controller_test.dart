import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/linux_system_controller.dart';
import 'package:kimnata/system_controller.dart';

void main() {
  final calls = <List<String>>[];
  setUp(calls.clear);

  LinuxSystemController create({int exitCode = 0, String session = 'x11'}) =>
      LinuxSystemController(
        sessionType: session,
        run: (program, arguments) async {
          calls.add([program, ...arguments]);
          return exitCode;
        },
      );

  Matcher failsWith(String code) => throwsA(
    isA<SystemActionException>().having((e) => e.message, 'message', code),
  );

  test('X11: сайт і слайди запускають правильні програми', () async {
    final controller = create();
    await controller.openUrl(Uri.parse('https://example.com/?a=1;reboot'));
    await controller.turnSlide(SlideDirection.next);
    await controller.turnSlide(SlideDirection.previous);
    expect(calls, [
      // Адреса лишається одним параметром, навіть якщо в ній є «;».
      ['xdg-open', 'https://example.com/?a=1;reboot'],
      ['xdotool', 'key', 'Next'],
      ['xdotool', 'key', 'Prior'],
    ]);
  });

  test('Wayland: слайди дають зрозумілу помилку, а сайт працює', () async {
    final controller = create(session: 'wayland');
    await expectLater(
      controller.turnSlide(SlideDirection.next),
      failsWith('wayland_unsupported'),
    );
    await controller.openUrl(Uri.parse('https://example.com'));
    expect(calls, [
      ['xdg-open', 'https://example.com'],
    ]);
  });

  test('помилки програм не губляться', () async {
    final controller = create(exitCode: 1);
    await expectLater(
      controller.openUrl(Uri.parse('https://example.com')),
      failsWith('open_url_failed'),
    );
    await expectLater(
      controller.turnSlide(SlideDirection.next),
      failsWith('key_press_failed'),
    );
  });

  test('якщо xdotool не встановлено, про це є окрема помилка', () async {
    final controller = LinuxSystemController(
      sessionType: 'x11',
      run: (program, arguments) async =>
          throw ProcessException(program, arguments),
    );
    await expectLater(
      controller.turnSlide(SlideDirection.next),
      failsWith('xdotool_missing'),
    );
  });
}
