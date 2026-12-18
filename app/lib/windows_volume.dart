import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Головна гучність Windows. Пакет win32 не має цього інтерфейсу,
/// тому описуємо його самі, як інтерфейс із [ComImport] у C#.
///
/// COM-об'єкт починається з таблиці адрес своїх функцій. Номери нижче —
/// місця в цій таблиці за файлом endpointvolume.h із Windows SDK.
/// Опублікований COM-інтерфейс не змінюється, тому номери сталі.
class IAudioEndpointVolume extends IUnknown implements ComInterface {
  IAudioEndpointVolume(super.ptr);

  static const _setLevelIndex = 7;
  static const _getLevelIndex = 9;
  static const _setMuteIndex = 14;
  static const _getMuteIndex = 15;

  Pointer<NativeFunction<T>> _function<T extends Function>(int index) =>
      Pointer.fromAddress(ptr.value[index]);

  /// Гучність від 0.0 до 1.0, як на повзунку Windows.
  double get level => using((arena) {
    final result = arena<Float>();
    final getLevel = _function<Int32 Function(VTablePointer, Pointer<Float>)>(
      _getLevelIndex,
    ).asFunction<int Function(VTablePointer, Pointer<Float>)>();
    _check(getLevel(ptr, result));
    return result.value;
  });

  set level(double value) {
    final setLevel =
        _function<Int32 Function(VTablePointer, Float, Pointer<GUID>)>(
          _setLevelIndex,
        ).asFunction<int Function(VTablePointer, double, Pointer<GUID>)>();
    _check(setLevel(ptr, value, nullptr));
  }

  bool get isMuted => using((arena) {
    final result = arena<Int32>();
    final getMute = _function<Int32 Function(VTablePointer, Pointer<Int32>)>(
      _getMuteIndex,
    ).asFunction<int Function(VTablePointer, Pointer<Int32>)>();
    _check(getMute(ptr, result));
    return result.value != FALSE;
  });

  set isMuted(bool value) {
    final setMute =
        _function<Int32 Function(VTablePointer, Int32, Pointer<GUID>)>(
          _setMuteIndex,
        ).asFunction<int Function(VTablePointer, int, Pointer<GUID>)>();
    _check(setMute(ptr, value ? TRUE : FALSE, nullptr));
  }

  static void _check(int code) {
    final result = HRESULT(code);
    if (result.isError) throw WindowsException(result);
  }
}

class _Companion extends ComCompanion<IAudioEndpointVolume> {
  const _Companion();

  @override
  IAudioEndpointVolume Function(VTablePointer) get fromPointer =>
      IAudioEndpointVolume.new;

  @override
  GUID get iid => GUID('{5CDF2C82-841E-4546-9722-0CF74078229A}');
}

bool _isPrepared = false;

/// Відкриває гучність поточних колонок або навушників і передає її в [use].
/// Щоразу питаємо Windows знову, бо навушники могли щойно під'єднати.
T withVolume<T>(T Function(IAudioEndpointVolume volume) use) {
  if (!_isPrepared) {
    // Вмикає COM для програми. Досить одного разу.
    CoIncrementMTAUsage();
    ComInterface.register<IAudioEndpointVolume>(const _Companion());
    _isPrepared = true;
  }
  // release() потрібен кожному COM-об'єкту, приблизно як Dispose() у C#.
  final enumerator = createInstance<IMMDeviceEnumerator>(MMDeviceEnumerator);
  try {
    final device = enumerator.getDefaultAudioEndpoint(eRender, eMultimedia);
    if (device == null) throw const WindowsException(E_FAIL);
    try {
      final volume = device.activate<IAudioEndpointVolume>(CLSCTX_ALL, null);
      try {
        return use(volume);
      } finally {
        volume.release();
      }
    } finally {
      device.release();
    }
  } finally {
    enumerator.release();
  }
}
