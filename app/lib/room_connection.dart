import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:uuid/uuid.dart';

import 'device_action.dart';
import 'system_controller.dart';

enum DeviceRole { controller, pc }

typedef OnlinePc = ({String deviceId, String name});

/// З'єднання із сервером. ChangeNotifier повідомляє екран про зміни,
/// як INotifyPropertyChanged у C#.
class RoomConnection extends ChangeNotifier {
  RoomConnection({
    required this.serverUrl,
    required this.role,
    required this.name,
    this.systemController,
  });

  final String serverUrl;
  final DeviceRole role;
  final String name;

  /// Потрібен лише для ролі `pc`.
  final SystemController? systemController;

  bool isOnline = false;
  List<OnlinePc> pcs = [];
  String message = 'Підключення…';

  late final io.Socket _socket;
  bool _disposed = false;

  void connect() {
    _socket = io.io(
      // Лише схема, адреса й порт: шлях після них Socket.IO вважає
      // назвою окремого каналу, і сервер відхилив би з'єднання.
      Uri.parse(serverUrl).origin,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .enableForceNew()
          .disableAutoConnect()
          .build(),
    );
    _socket.onConnect((_) => _sayHello());
    _socket.onDisconnect((_) => _setOffline("З'єднання втрачено"));
    _socket.onConnectError((_) => _setOffline('Сервер недоступний'));
    _socket.on('device:status', _onStatus);
    _socket.on('command:execute', _onExecute);
    _socket.on('command:result', _onResult);
    _socket.connect();
  }

  Future<void> sendAction(String deviceId, DeviceAction action) async {
    // Без з'єднання пакет відклав би команду й виконав її пізніше.
    if (!isOnline) return _update("Немає з'єднання");

    final error = await _request('command:execute', {
      'commandId': const Uuid().v4(),
      'deviceId': deviceId,
      'action': action.toJson(),
    });
    if (error != null) _update('Помилка: ${_errorText(error)}');
  }

  Future<void> _sayHello() async {
    // Після кожного перепідключення треба представитися знову.
    final error = await _request('device:hello', {
      'role': role.name,
      'name': name,
    });
    if (error != null) return _setOffline('Помилка: ${_errorText(error)}');
    isOnline = true;
    _update('Підключено');
  }

  /// Повертає null у разі успіху або код помилки.
  Future<String?> _request(String event, Map<String, Object> data) async {
    try {
      final Object? reply = await _socket
          .emitWithAckAsync(event, data)
          .timeout(const Duration(seconds: 5));
      return switch (reply) {
        {'ok': true} => null,
        {'ok': false, 'error': final String error} => error,
        _ => 'invalid_reply',
      };
    } on TimeoutException {
      return 'timeout';
    }
  }

  void _onStatus(Object? data) {
    if (data case {'devices': final List<Object?> devices}) {
      pcs = [
        for (final device in devices)
          if (device case {
            'deviceId': final String deviceId,
            'name': final String name,
          })
            (deviceId: deviceId, name: name),
      ];
      _update(message);
    }
  }

  // Працює на ПК: ще раз перевіряє команду, виконує її та звітує.
  Future<void> _onExecute(Object? data) async {
    final controller = systemController;
    if (role != DeviceRole.pc || controller == null) return;
    if (data case {
      'commandId': final String commandId,
      'action': final Object? json,
    }) {
      final error = await _execute(controller, DeviceAction.tryParse(json));
      if (_disposed) return;
      _socket.emit('command:result', {
        'commandId': commandId,
        'ok': error == null,
        'error': ?error,
      });
      _update(
        error == null ? 'Команду виконано' : 'Помилка: ${_errorText(error)}',
      );
    }
  }

  Future<String?> _execute(
    SystemController controller,
    DeviceAction? action,
  ) async {
    try {
      switch (action) {
        case OpenUrlAction(:final url):
          await controller.openUrl(url);
        case SlidesAction(:final direction):
          await controller.turnSlide(direction);
        case null:
          return 'invalid_action';
      }
      return null;
    } on SystemActionException catch (exception) {
      return exception.message;
    }
  }

  void _onResult(Object? data) {
    switch (data) {
      case {'ok': true}:
        _update('ПК виконав команду');
      case {'ok': false, 'error': final String error}:
        _update('Помилка: ${_errorText(error)}');
    }
  }

  String _errorText(String code) => switch (code) {
    'timeout' => 'немає відповіді',
    'device_offline' => 'ПК не підключений',
    'invalid_data' || 'invalid_action' => 'недозволена дія',
    'open_url_failed' => 'не вдалося відкрити сайт',
    'key_press_failed' => 'не вдалося натиснути клавішу',
    'xdotool_missing' => 'на ПК не встановлено xdotool',
    'wayland_unsupported' =>
      'у сеансі Wayland слайди не гортаються, увійдіть у сеанс X11',
    _ => code,
  };

  void _setOffline(String text) {
    isOnline = false;
    pcs = [];
    _update(text);
  }

  void _update(String text) {
    if (_disposed) return;
    message = text;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _socket.dispose();
    super.dispose();
  }
}
