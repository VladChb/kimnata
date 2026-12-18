import 'dart:io';

import 'device_action.dart';
import 'system_controller.dart';

/// Запускає програму й повертає код її завершення та надрукований текст.
/// У тестах замість справжнього запуску підставляємо свою функцію.
typedef ProgramRunner = Future<ProcessResult> Function(
  String program,
  List<String> arguments,
);

// Process.run запускає програму напряму, без оболонки,
// тому текст із адреси не може стати окремою командою.
Future<ProcessResult> _runProgram(String program, List<String> arguments) =>
    Process.run(program, arguments);

class LinuxSystemController implements SystemController {
  LinuxSystemController({this.run = _runProgram, String? sessionType})
    : _sessionType = sessionType ?? Platform.environment['XDG_SESSION_TYPE'];

  final ProgramRunner run;
  final String? _sessionType;

  @override
  Future<void> openUrl(Uri url) =>
      _open('xdg-open', [url.toString()], 'open_url_failed');

  @override
  Future<void> launch(LaunchKind kind, String path) => switch (kind) {
    // Програми в Linux додають ярликами .desktop, їх запускає gio.
    LaunchKind.app => _open('gio', ['launch', path], 'launch_failed'),
    LaunchKind.file => _open('xdg-open', [path], 'launch_failed'),
  };

  Future<void> _open(
    String program,
    List<String> arguments,
    String errorCode,
  ) async {
    try {
      // Іноді команда чекає, доки закриють відкрите вікно.
      // Якщо за 3 секунди помилки немає, вважаємо, що все відкрито.
      final result = await run(program, arguments).timeout(
        const Duration(seconds: 3),
        onTimeout: () => ProcessResult(0, 0, '', ''),
      );
      if (result.exitCode != 0) throw SystemActionException(errorCode);
    } on ProcessException {
      throw SystemActionException(errorCode);
    }
  }

  @override
  Future<void> showScreen(bool isFull) async {
    if (!isFull) return;
    try {
      // Виводить вікно застосунку наперед. Якщо не вийшло, віджет однаково
      // показано, тому помилку не повідомляємо.
      await run('xdotool', ['search', '--pid', '$pid', 'windowactivate']);
    } on ProcessException {
      return;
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
      final result = await run('xdotool', ['key', key]);
      if (result.exitCode != 0) {
        throw const SystemActionException('key_press_failed');
      }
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
      final result = await run('playerctl', [argument]);
      if (result.exitCode != 0) {
        throw const SystemActionException('media_failed');
      }
    } on ProcessException {
      throw const SystemActionException('playerctl_missing');
    }
  }

  /// Назва, під якою wpctl розуміє поточні колонки або навушники.
  static const _speaker = '@DEFAULT_AUDIO_SINK@';

  @override
  Future<void> setVolume(int level) =>
      _changeSound(['set-volume', _speaker, '$level%']);

  @override
  Future<void> setMuted(bool isMuted) =>
      _changeSound(['set-mute', _speaker, isMuted ? '1' : '0']);

  Future<void> _changeSound(List<String> arguments) async {
    try {
      final result = await run('wpctl', arguments);
      if (result.exitCode != 0) {
        throw const SystemActionException('sound_failed');
      }
    } on ProcessException {
      throw const SystemActionException('wpctl_missing');
    }
  }

  @override
  Future<Sound?> readSound() async {
    try {
      final result = await run('wpctl', ['get-volume', _speaker]);
      // Відповідь має вигляд «Volume: 0.40» або «Volume: 0.40 [MUTED]».
      final text = '${result.stdout}';
      final match = RegExp(r'^Volume: (\d+)[.,](\d+)').firstMatch(text);
      if (result.exitCode != 0 || match == null) return null;
      final level = double.parse('${match[1]}.${match[2]}') * 100;
      return (
        // Linux дозволяє гучність понад 100%, а наш протокол ні.
        level: level.round().clamp(0, 100),
        isMuted: text.contains('[MUTED]'),
      );
    } on ProcessException {
      return null;
    }
  }

  @override
  Future<void> controlPower(PowerCommand command) async {
    final (program, argument) = switch (command) {
      PowerCommand.lock => ('loginctl', 'lock-session'),
      PowerCommand.sleep => ('systemctl', 'suspend'),
      PowerCommand.shutdown => ('systemctl', 'poweroff'),
    };
    try {
      final result = await run(program, [argument]);
      if (result.exitCode != 0) {
        throw const SystemActionException('power_failed');
      }
    } on ProcessException {
      throw const SystemActionException('power_failed');
    }
  }
}
