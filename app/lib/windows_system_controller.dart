import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'device_action.dart';
import 'system_controller.dart';

/// Викликає функції Windows напряму, як P/Invoke у C#.
class WindowsSystemController implements SystemController {
  @override
  Future<void> openUrl(Uri url) async {
    // Arena звільняє всю виділену пам'ять після завершення блоку.
    using((arena) {
      final result = ShellExecute(
        null,
        arena.pcwstr('open'),
        arena.pcwstr(url.toString()),
        null,
        null,
        SW_SHOWNORMAL,
      );
      // За документацією Windows успіх означає значення, більше за 32.
      if (result.address <= 32) {
        throw const SystemActionException('open_url_failed');
      }
    });
  }

  @override
  Future<void> turnSlide(SlideDirection direction) async {
    // Page Down і Page Up гортають слайди в PowerPoint та Impress.
    final key = direction == SlideDirection.next ? VK_NEXT : VK_PRIOR;

    using((arena) {
      // Натискання складається з двох подій: клавішу натиснули й відпустили.
      final inputs = arena<INPUT>(2);
      for (var i = 0; i < 2; i++) {
        final input = inputs[i];
        input.type = INPUT_KEYBOARD;
        input.Anonymous.ki.wVk = key;
        input.Anonymous.ki.dwFlags = i == 0
            ? KEYEVENTF_EXTENDEDKEY
            : KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP;
      }
      final sent = SendInput(2, inputs, sizeOf<INPUT>()).value;
      if (sent != 2) throw const SystemActionException('key_press_failed');
    });
  }
}
