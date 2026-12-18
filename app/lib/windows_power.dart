import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Який сон підтримує ПК.
/// [standard] (S3) вимикає майже все, крім пам'яті.
/// [modern] (S0) лишає ПК у стані, схожому на сон телефона.
enum SleepType { standard, modern, none }

SleepType readSleepType() => using((arena) {
  // Windows заповнює структуру SYSTEM_POWER_CAPABILITIES. Нам потрібні
  // два однобайтові поля, їхні місця взято з winnt.h у Windows SDK.
  const size = 76;
  const systemS3 = 5;
  const modernStandby = 20;
  final data = arena<Uint8>(size);
  final status = CallNtPowerInformation(
    SystemPowerCapabilities,
    null,
    0,
    data,
    size,
  );
  if (status != 0) return SleepType.none;
  if (data[systemS3] != 0) return SleepType.standard;
  return data[modernStandby] != 0 ? SleepType.modern : SleepType.none;
});

/// Повертає false, якщо Windows відмовила.
bool startSleep() => switch (readSleepType()) {
  SleepType.standard => _suspend(),
  SleepType.modern => _turnOffScreen(),
  SleepType.none => false,
};

bool _suspend() {
  // Цієї функції немає в пакеті win32, тому беремо її з бібліотеки Windows,
  // як [DllImport("powrprof.dll")] у C#.
  final setSuspendState = DynamicLibrary.open('powrprof.dll')
      .lookupFunction<
        Uint8 Function(Uint8, Uint8, Uint8),
        int Function(int, int, int)
      >('SetSuspendState');
  // Нулі: звичайний сон, а не гібернація; без примусу;
  // будильники Windows можуть розбудити ПК.
  return setSuspendState(0, 0, 0) != 0;
}

bool _turnOffScreen() {
  // Для Modern Standby окремої функції сну немає.
  // Після вимкнення екрана Windows засинає сама.
  const turnOff = 2;
  return PostMessage(
    HWND_BROADCAST,
    WM_SYSCOMMAND,
    const WPARAM(SC_MONITORPOWER),
    const LPARAM(turnOff),
  ).value;
}
