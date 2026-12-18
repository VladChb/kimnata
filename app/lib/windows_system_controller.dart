import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'device_action.dart';
import 'system_controller.dart';
import 'windows_power.dart';
import 'windows_screen.dart';
import 'windows_volume.dart';

/// Викликає функції Windows напряму, як P/Invoke у C#.
class WindowsSystemController implements SystemController {
  final _screen = WindowsScreen();

  @override
  Future<void> showScreen(bool isFull) async =>
      isFull ? _screen.show() : _screen.hide();

  @override
  Future<void> openUrl(Uri url) async {
    if (!_open(url.toString())) {
      throw const SystemActionException('open_url_failed');
    }
  }

  @override
  Future<void> launch(LaunchKind kind, String path) async {
    // Для зниклого файлу Windows показала б власне вікно помилки на ПК,
    // а людина дивиться на телефон.
    if (!File(path).existsSync()) {
      throw const SystemActionException('launch_failed');
    }
    // Windows сама вибирає: програму запускає, а файл відкриває
    // програмою за замовчуванням.
    if (!_open(path, folder: File(path).parent.path)) {
      throw const SystemActionException('launch_failed');
    }
  }

  /// Те саме, що подвійне натискання у Провіднику.
  bool _open(String target, {String? folder}) {
    // Arena звільняє всю виділену пам'ять після завершення блоку.
    return using((arena) {
      final result = ShellExecute(
        null,
        arena.pcwstr('open'),
        arena.pcwstr(target),
        null,
        folder == null ? null : arena.pcwstr(folder),
        SW_SHOWNORMAL,
      );
      // За документацією Windows успіх означає значення, більше за 32.
      return result.address > 32;
    });
  }

  @override
  Future<void> controlSlides(SlideCommand command) async {
    switch (command) {
      // Page Down і Page Up гортають слайди в PowerPoint та Impress.
      case SlideCommand.next:
        _pressKey(VK_NEXT, isExtended: true);
      case SlideCommand.previous:
        _pressKey(VK_PRIOR, isExtended: true);
      // B ховає слайд, друге натискання його повертає.
      case SlideCommand.black:
        _pressKey(VK_B, isExtended: false);
    }
  }

  @override
  Future<void> controlMedia(MediaCommand command) async {
    // Ці клавіші Windows сама передає програмі, яка зараз грає.
    final key = switch (command) {
      MediaCommand.playPause => VK_MEDIA_PLAY_PAUSE,
      MediaCommand.next => VK_MEDIA_NEXT_TRACK,
      MediaCommand.previous => VK_MEDIA_PREV_TRACK,
    };
    _pressKey(key, isExtended: true);
  }

  @override
  Future<void> setVolume(int level) async =>
      _changeSound((volume) => volume.level = level / 100);

  @override
  Future<void> setMuted(bool isMuted) async =>
      _changeSound((volume) => volume.isMuted = isMuted);

  void _changeSound(void Function(IAudioEndpointVolume volume) change) {
    try {
      withVolume(change);
    } on WindowsException {
      throw const SystemActionException('sound_failed');
    }
  }

  @override
  Future<Sound?> readSound() async {
    try {
      return withVolume<Sound>(
        (volume) =>
            (level: (volume.level * 100).round(), isMuted: volume.isMuted),
      );
    } on WindowsException {
      return null;
    }
  }

  @override
  Future<void> controlPower(PowerCommand command) async {
    final isDone = switch (command) {
      PowerCommand.lock => LockWorkStation().value,
      PowerCommand.sleep => startSleep(),
      PowerCommand.shutdown => await _shutdown(),
    };
    if (!isDone) throw const SystemActionException('power_failed');
  }

  Future<bool> _shutdown() async {
    try {
      // Повний шлях, щоб не запустити чужу програму з такою ж назвою.
      // З часом 0 Windows не закриває програми примусом, тому
      // незбережений документ може затримати вимкнення.
      final result = await Process.run(
        '${Platform.environment['SystemRoot']}\\System32\\shutdown.exe',
        ['/s', '/t', '0'],
      );
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  /// [isExtended] — клавіша з додаткового блоку: навігація або мультимедіа.
  void _pressKey(VIRTUAL_KEY key, {required bool isExtended}) {
    final flags = isExtended ? KEYEVENTF_EXTENDEDKEY : KEYBD_EVENT_FLAGS(0);
    using((arena) {
      // Натискання складається з двох подій: клавішу натиснули й відпустили.
      final inputs = arena<INPUT>(2);
      for (var i = 0; i < 2; i++) {
        final input = inputs[i];
        input.type = INPUT_KEYBOARD;
        input.Anonymous.ki.wVk = key;
        input.Anonymous.ki.dwFlags = i == 0 ? flags : flags | KEYEVENTF_KEYUP;
      }
      final sent = SendInput(2, inputs, sizeOf<INPUT>()).value;
      if (sent != 2) throw const SystemActionException('key_press_failed');
    });
  }
}
