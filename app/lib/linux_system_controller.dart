import 'dart:io';

import 'device_action.dart';
import 'system_controller.dart';

/// Запускає програму й повертає код її завершення.
/// У тестах замість справжнього запуску підставляємо свою функцію.
typedef ProgramRunner = Future<int> Function(
  String program,
  List<String> arguments,
);

Future<int> _runProgram(String program, List<String> arguments) async {
  // Process.run запускає програму напряму, без оболонки,
  // тому текст із адреси не може стати окремою командою.
  final result = await Process.run(program, arguments);
  return result.exitCode;
}

class LinuxSystemController implements SystemController {
  LinuxSystemController({this.run = _runProgram, String? sessionType})
    : _sessionType = sessionType ?? Platform.environment['XDG_SESSION_TYPE'];

  final ProgramRunner run;
  final String? _sessionType;

  @override
  Future<void> openUrl(Uri url) async {
    try {
      // Іноді xdg-open чекає, доки закриють браузер.
      // Якщо за 3 секунди помилки немає, вважаємо, що сайт відкрито.
      final exitCode = await run('xdg-open', [
        url.toString(),
      ]).timeout(const Duration(seconds: 3), onTimeout: () => 0);
      if (exitCode != 0) throw const SystemActionException('open_url_failed');
    } on ProcessException {
      throw const SystemActionException('open_url_failed');
    }
  }

  @override
  Future<void> controlSlides(SlideCommand command) async {
    // Wayland не дозволяє одній програмі натискати клавіші в іншій.
    if (_sessionType == 'wayland') {
      throw const SystemActionException('wayland_unsupported');
    }
    // Next і Prior — це назви клавіш Page Down і Page Up в X11.
    final key = switch (command) {
      SlideCommand.next => 'Next',
      SlideCommand.previous => 'Prior',
      SlideCommand.black => 'b',
    };
    try {
      final exitCode = await run('xdotool', ['key', key]);
      if (exitCode != 0) throw const SystemActionException('key_press_failed');
    } on ProcessException {
      throw const SystemActionException('xdotool_missing');
    }
  }

  @override
  Future<void> controlMedia(MediaCommand command) async {
    // playerctl звертається до програвача напряму, без клавіш,
    // тому працює і в X11, і у Wayland.
    final argument = switch (command) {
      MediaCommand.playPause => 'play-pause',
      MediaCommand.next => 'next',
      MediaCommand.previous => 'previous',
    };
    try {
      final exitCode = await run('playerctl', [argument]);
      if (exitCode != 0) throw const SystemActionException('media_failed');
    } on ProcessException {
      throw const SystemActionException('playerctl_missing');
    }
  }
}
