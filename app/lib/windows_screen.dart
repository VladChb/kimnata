import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Розгортає вікно застосунку на весь екран і повертає його назад.
class WindowsScreen {
  HWND? _window;
  int _style = 0;

  /// Розмір і місце вікна до розгортання. Пам'ять потрібна, доки працює
  /// застосунок, тому її не звільняємо.
  final _placement = calloc<WINDOWPLACEMENT>()
    ..ref.length = sizeOf<WINDOWPLACEMENT>();

  void show() {
    if (_window != null) return;
    final window = _findWindow();
    if (window == null) return;
    _window = window;

    GetWindowPlacement(window, _placement);
    _style = GetWindowLongPtr(window, GWL_STYLE).value;
    // Згорнуте вікно спершу повертаємо, інакше розмір не застосується.
    ShowWindow(window, SW_RESTORE);
    // Без рамки й заголовка.
    SetWindowLongPtr(window, GWL_STYLE, _style & ~WS_OVERLAPPEDWINDOW);
    using((arena) {
      final info = arena<MONITORINFO>()..ref.cbSize = sizeOf<MONITORINFO>();
      final monitor = MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
      if (!GetMonitorInfo(monitor, info)) return;
      final RECT(:left, :top, :right, :bottom) = info.ref.rcMonitor;
      // Windows не дає програмі у фоні забрати фокус, тому віджет
      // показуємо поверх усіх вікон.
      SetWindowPos(
        window,
        HWND_TOPMOST,
        left,
        top,
        right - left,
        bottom - top,
        SWP_FRAMECHANGED | SWP_SHOWWINDOW,
      );
    });
    SetForegroundWindow(window);
    _setExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED);
  }

  void hide() {
    final window = _window;
    if (window == null) return;
    _window = null;
    SetWindowLongPtr(window, GWL_STYLE, _style);
    SetWindowPlacement(window, _placement);
    SetWindowPos(
      window,
      HWND_NOTOPMOST,
      0,
      0,
      0,
      0,
      SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED,
    );
    _setExecutionState(ES_CONTINUOUS);
  }

  /// Шукає вікно саме цього процесу: застосунок можуть відкрити двічі.
  HWND? _findWindow() => using((arena) {
    final className = arena.pcwstr('FLUTTER_RUNNER_WIN32_WINDOW');
    final processId = arena<Uint32>();
    HWND? window;
    while (true) {
      window = FindWindowEx(null, window, className, null).value;
      if (window.address == 0) return null;
      GetWindowThreadProcessId(window, processId);
      if (processId.value == GetCurrentProcessId()) return window;
    }
  });

  /// Не дає Windows вимкнути екран, доки показано віджет.
  /// Цієї функції немає в пакеті win32, як і SetSuspendState.
  void _setExecutionState(int state) => DynamicLibrary.open('kernel32.dll')
      .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
        'SetThreadExecutionState',
      )(state);
}
