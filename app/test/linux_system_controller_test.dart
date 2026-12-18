import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/linux_system_controller.dart';
import 'package:kimnata/system_controller.dart';

void main() {
  final calls = <List<String>>[];
  setUp(calls.clear);

  LinuxSystemController create({
    int exitCode = 0,
    String session = 'x11',
    String output = '',
  }) => LinuxSystemController(
    sessionType: session,
    run: (program, arguments) async {
      calls.add([program, ...arguments]);
      return ProcessResult(0, exitCode, output, '');
    },
  );

  Matcher failsWith(String code) => throwsA(
    isA<SystemActionException>().having((e) => e.message, 'message', code),
  );

  test('X11: сайт і слайди запускають правильні програми', () async {
    final controller = create();
    await controller.openUrl(Uri.parse('https://example.com/?a=1;reboot'));
    await controller.controlSlides(SlideCommand.next);
    await controller.controlSlides(SlideCommand.previous);
    await controller.controlSlides(SlideCommand.black);
    expect(calls, [
      // Адреса лишається одним параметром, навіть якщо в ній є «;».
      ['xdg-open', 'https://example.com/?a=1;reboot'],
      ['xdotool', 'key', 'Next'],
      ['xdotool', 'key', 'Prior'],
      ['xdotool', 'key', 'b'],
    ]);
  });

  test('Wayland: слайди дають зрозумілу помилку, а сайт працює', () async {
    final controller = create(session: 'wayland');
    await expectLater(
      controller.controlSlides(SlideCommand.next),
      failsWith('wayland_unsupported'),
    );
    await controller.openUrl(Uri.parse('https://example.com'));
    expect(calls, [
      ['xdg-open', 'https://example.com'],
    ]);
  });

  test('музикою керує playerctl, зокрема у Wayland', () async {
    final controller = create(session: 'wayland');
    for (final command in MediaCommand.values) {
      await controller.controlMedia(command);
    }
    expect(calls, [
      ['playerctl', 'play-pause'],
      ['playerctl', 'next'],
      ['playerctl', 'previous'],
    ]);
  });

  test('гучність змінює wpctl', () async {
    final controller = create();
    await controller.setVolume(40);
    await controller.setMuted(true);
    await controller.setMuted(false);
    expect(calls, [
      ['wpctl', 'set-volume', '@DEFAULT_AUDIO_SINK@', '40%'],
      ['wpctl', 'set-mute', '@DEFAULT_AUDIO_SINK@', '1'],
      ['wpctl', 'set-mute', '@DEFAULT_AUDIO_SINK@', '0'],
    ]);
  });

  test('відповідь wpctl перетворюється на гучність', () async {
    for (final (output, sound) in [
      ('Volume: 0.40\n', (level: 40, isMuted: false)),
      ('Volume: 0,29 [MUTED]\n', (level: 29, isMuted: true)),
      ('Volume: 1.50\n', (level: 100, isMuted: false)),
      ('щось інше', null),
    ]) {
      expect(await create(output: output).readSound(), sound, reason: output);
    }
    expect(
      await create(exitCode: 1, output: 'Volume: 0.40').readSound(),
      isNull,
    );
  });

  test('живленням керують loginctl і systemctl', () async {
    final controller = create();
    for (final command in PowerCommand.values) {
      await controller.controlPower(command);
    }
    expect(calls, [
      ['loginctl', 'lock-session'],
      ['systemctl', 'suspend'],
      ['systemctl', 'poweroff'],
    ]);
    await expectLater(
      create(exitCode: 1).controlPower(PowerCommand.sleep),
      failsWith('power_failed'),
    );
  });

  test('програми запускає gio, а файли відкриває xdg-open', () async {
    final controller = create();
    await controller.launch(
      LaunchKind.app,
      '/usr/share/applications/a.desktop',
    );
    await controller.launch(LaunchKind.file, '/home/me/Мій захист; rm.odp');
    expect(calls, [
      ['gio', 'launch', '/usr/share/applications/a.desktop'],
      ['xdg-open', '/home/me/Мій захист; rm.odp'],
    ]);
    await expectLater(
      create(exitCode: 2).launch(LaunchKind.file, '/немає'),
      failsWith('launch_failed'),
    );
  });

  test('помилки програм не губляться', () async {
    final controller = create(exitCode: 1);
    await expectLater(
      controller.openUrl(Uri.parse('https://example.com')),
      failsWith('open_url_failed'),
    );
    await expectLater(
      controller.controlSlides(SlideCommand.next),
      failsWith('key_press_failed'),
    );
    await expectLater(
      controller.controlMedia(MediaCommand.next),
      failsWith('media_failed'),
    );
    await expectLater(controller.setVolume(40), failsWith('sound_failed'));
  });

  test('якщо програму не встановлено, про це є окрема помилка', () async {
    final controller = LinuxSystemController(
      sessionType: 'x11',
      run: (program, arguments) async =>
          throw ProcessException(program, arguments),
    );
    await expectLater(
      controller.controlSlides(SlideCommand.next),
      failsWith('xdotool_missing'),
    );
    await expectLater(
      controller.controlMedia(MediaCommand.next),
      failsWith('playerctl_missing'),
    );
    await expectLater(controller.setMuted(true), failsWith('wpctl_missing'));
    expect(await controller.readSound(), isNull);
  });
}
