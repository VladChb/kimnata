import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Offset;
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:uuid/uuid.dart';

import 'board.dart';
import 'command_guard.dart';
import 'device_action.dart';
import 'error_text.dart';
import 'hosted_room.dart';
import 'launch_items.dart';
import 'screen_room.dart';
import 'screen_widget.dart';
import 'system_controller.dart';
import 'template_run.dart';
import 'weather.dart';

enum DeviceRole { controller, pc }

/// Запис зі списку ПК. Шляху пульт не знає.
typedef RemoteItem = ({String id, LaunchKind kind, String name, bool isPhoto});

typedef RemotePc = ({
  String deviceId,
  String name,

  /// Телефон, планшет або браузер: показує віджети, а команд ПК не виконує.
  bool isScreenOnly,
  bool isOnline,

  /// null, якщо ПК ще жодного разу не підключався.
  DateTime? lastSeenAt,

  /// null, якщо ПК офлайн або ще не повідомив гучність.
  Sound? sound,
  List<RemoteItem> items,
});

/// З'єднання із сервером. ChangeNotifier повідомляє екран про зміни,
/// як INotifyPropertyChanged у C#.
class RoomConnection extends ChangeNotifier {
  /// Пульт показує серверу токен власника.
  RoomConnection.controller({required this.serverUrl, required String token})
    : role = DeviceRole.controller,
      systemController = null,
      launchItems = null,
      onNameChanged = null,
      _auth = {'token': token};

  /// ПК показує ключ, отриманий під час підключення за кодом.
  RoomConnection.pc({
    required this.serverUrl,
    required String deviceKey,
    required SystemController this.systemController,
    required LaunchItems this.launchItems,
    this.onNameChanged,
  }) : role = DeviceRole.pc,
       _auth = {'deviceKey': deviceKey};

  static const _keyInvalid = 'Ключ цього ПК не діє. Підключіть його знову';
  static const _retryDelay = Duration(seconds: 3);

  /// За цей час відповідь ПК встигає дійти до сервера.
  static const _powerDelay = Duration(seconds: 1);

  final String serverUrl;
  final DeviceRole role;

  /// null для пульта: він команди не виконує.
  final SystemController? systemController;

  /// null для пульта. Програми й файли, які дозволив власник.
  final LaunchItems? launchItems;

  /// Повідомляє ПК його назву з бази.
  final ValueChanged<String>? onNameChanged;
  final Map<String, String> _auth;

  bool isOnline = false;

  /// Усі ПК власника, зокрема вимкнені.
  List<RemotePc> pcs = [];

  /// Останні відомі запуски шаблонів. Ключ: номер шаблону.
  final runs = <String, TemplateRun>{};

  /// Кімната, яку веде власник, або null. Під час розриву лишається
  /// на екрані, а після підключення сервер надсилає свіжий стан.
  HostedRoom? hostedRoom;
  String message = 'Підключення…';

  /// Працює на пристрої: віджет, який зараз на екрані, або null.
  ScreenWidget? shownWidget;

  /// Шлях до фото для показаного віджета.
  String? shownPhotoPath;

  /// Працює на пристрої: відкрита кімната власника або null.
  ScreenRoom? screenRoom;

  /// Малюнок спільної дошки. Має власне сповіщення, тому кожна лінія
  /// перемальовує лише полотно, а не весь екран.
  final board = Board();

  /// Працює на пристрої: замість віджета показуємо великий екран кімнати.
  bool isRoomShown = false;

  bool get isScreenBusy => shownWidget != null || isRoomShown;

  // Створюється під час першого звертання, а з'єднується в connect().
  late final io.Socket _socket = io.io(
    // Лише схема, адреса й порт: шлях після них Socket.IO вважає
    // назвою окремого каналу, і сервер відхилив би з'єднання.
    Uri.parse(serverUrl).origin,
    io.OptionBuilder()
        .setTransports(['websocket'])
        .enableForceNew()
        .disableAutoConnect()
        .setAuth(_auth)
        .build(),
  );
  Timer? _retryTimer;
  Timer? _powerTimer;
  bool _isRemoved = false;

  /// Пульт щойно попросив ПК заснути або вимкнутися. Відповідь тоді
  /// означає лише, що команду прийнято.
  bool _isStopping = false;

  /// Не створюємо заново після розриву, щоб пам'ятати виконані команди.
  final _guard = CommandGuard();
  bool _disposed = false;

  void connect() {
    _socket.onConnect((_) {
      isOnline = true;
      _update('Підключено');
      _reportSound();
      _reportItems();
    });
    launchItems?.addListener(_reportItems);
    _socket.onDisconnect(
      (_) => _setOffline(_isRemoved ? _keyInvalid : "З'єднання втрачено"),
    );
    _socket.onConnectError(_onConnectError);
    _socket.on('device:status', _onStatus);
    _socket.on('device:info', (Object? data) {
      if (data case {
        'name': final String name,
        'serverTime': final int serverTime,
      }) {
        _guard.syncTime(serverTime);
        onNameChanged?.call(name);
      }
    });
    _socket.on('device:removed', (_) => _isRemoved = true);
    _socket.on('command:execute', _onExecute);
    _socket.on('command:result', _onResult);
    _socket.on('session:state', (Object? data) {
      if (data case {'session': final Object? session}) {
        hostedRoom = HostedRoom.tryParse(session);
        if (hostedRoom is! HostedBoard && hostedRoom is! HostedDrawing) {
          board.clear();
        }
        _update(message);
      }
    });
    _socket.on('session:screen', (Object? data) {
      if (data case {'session': final Object? session}) {
        screenRoom = ScreenRoom.tryParse(session);
        if (screenRoom is! ScreenBoard && screenRoom is! ScreenDrawing) {
          board.clear();
        }
        // Кімнату закрили, тому показувати більше нічого.
        if (screenRoom == null && isRoomShown) hideWidget();
        _update(message);
      }
    });
    _socket.on('board:snapshot', board.replace);
    _socket.on('board:change', board.apply);
    _socket.on('template:progress', _onRun);
    _socket.on('template:finished', _onRun);
    _socket.connect();
  }

  Future<void> sendAction(String deviceId, DeviceAction action) async {
    // Без з'єднання пакет відклав би команду й виконав її пізніше.
    if (!isOnline) return _update("Немає з'єднання");

    _isStopping = action is PowerAction && action.command.stopsPc;
    final error = await _request('command:execute', {
      'commandId': const Uuid().v4(),
      'deviceId': deviceId,
      'action': action.toJson(),
    });
    if (error != null) _update('Помилка: ${errorText(error)}');
  }

  /// Повертає null, якщо сервер почав запуск, або код помилки.
  Future<String?> runTemplate(String id) => _sendTemplate('template:run', id);

  Future<String?> stopTemplate(String id) => _sendTemplate('template:stop', id);

  Future<String?> _sendTemplate(String event, String id) async {
    // Без з'єднання пакет відклав би запуск і виконав його пізніше.
    if (!isOnline) return 'server_unavailable';
    return _request(event, {'templateId': id});
  }

  /// Повертає null у разі успіху або код помилки.
  Future<String?> controlRoom(String id, RoomCommand command) async {
    if (!isOnline) return 'server_unavailable';
    return _request('session:control', {
      'sessionId': id,
      'command': command.name,
    });
  }

  /// Починає голосування. Повертає null у разі успіху або код помилки.
  Future<String?> startPoll(
    String id,
    String text,
    List<String> options,
  ) async {
    if (!isOnline) return 'server_unavailable';
    return _request('poll:start', {
      'sessionId': id,
      'text': text,
      'options': options,
    });
  }

  /// Прибирає слово з хмари. Повертає null у разі успіху або код помилки.
  Future<String?> removeWord(String id, String text) async {
    if (!isOnline) return 'server_unavailable';
    return _request('words:remove', {'sessionId': id, 'text': text});
  }

  /// Працює на пристрої: погода для віджета. Повертає погоду або код помилки.
  Future<WeatherReply> loadWeather(String city) async {
    if (!isOnline) return (weather: null, error: 'server_unavailable');
    final Object? reply;
    try {
      reply = await _socket
          .emitWithAckAsync('weather:get', {'city': city})
          // Сервер сам чекає на сервіс погоди до 8 секунд.
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      return (weather: null, error: 'timeout');
    }
    return switch (reply) {
      {'ok': true, 'weather': final Object? json} => (
        weather: Weather.tryParse(json),
        error: null,
      ),
      {'ok': false, 'error': final String error} => (
        weather: null,
        error: error,
      ),
      _ => (weather: null, error: 'invalid_reply'),
    };
  }

  /// Події дошки. Повертають null у разі успіху або код помилки.
  /// Лінію надсилаємо, не чекаючи відповіді: Socket.IO зберігає порядок.
  Future<String?> startStroke(int color, int size, Offset point) =>
      _sendBoard('board:stroke_start', {
        'color': color,
        'size': size,
        'points': [_point(point)],
      });

  Future<String?> addStrokePoints(List<Offset> points) =>
      _sendBoard('board:stroke_points', {
        'points': [for (final point in points) _point(point)],
      });

  void endStroke() => _sendBoard('board:stroke_end', {});

  Future<String?> addNote(int color, Offset point, String text) => _sendBoard(
    'board:note',
    {'color': color, 'point': _point(point), 'text': text},
  );

  /// Прибирає останню дію ведучого, а не учасників.
  Future<String?> undoBoard() => _sendBoard('board:undo', {});

  Future<String?> clearBoard() => _sendBoard('board:clear', {});

  Future<String?> _sendBoard(String event, Map<String, Object> data) async {
    // Без з'єднання пакет надіслав би частини пізніше, коли вони вже зайві.
    if (!isOnline) return 'server_unavailable';
    return _request(event, data);
  }

  static List<int> _point(Offset point) => [point.dx.round(), point.dy.round()];

  void _onRun(Object? data) {
    final run = TemplateRun.tryParse(data);
    if (run == null) return;
    runs[run.templateId] = run;
    _update(message);
  }

  void _onConnectError(Object? error) {
    switch (error) {
      // Токен або ключ не діє. Пробувати знову немає сенсу.
      case {'message': 'unauthorized'}:
        _setOffline(
          role == DeviceRole.pc
              ? _keyInvalid
              : 'Вхід більше не діє. Вийдіть і увійдіть знову',
        );
      // Наприклад, база ще не запустилася. Після відмови сервера
      // пакет сам не перепідключається, тому робимо це тут.
      case {'message': 'internal_error'}:
        _setOffline('Помилка сервера, пробую знову');
        _retryTimer?.cancel();
        _retryTimer = Timer(_retryDelay, _socket.connect);
      // Немає мережі: пакет пробує знову сам.
      default:
        _setOffline('Сервер недоступний');
    }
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
            'online': final bool isOnline,
            'lastSeenAt': final String? lastSeenAt,
          })
            (
              deviceId: deviceId,
              name: name,
              isScreenOnly: switch (device['platform']) {
                'android' || 'web' => true,
                _ => false,
              },
              isOnline: isOnline,
              lastSeenAt: lastSeenAt == null
                  ? null
                  : DateTime.tryParse(lastSeenAt),
              sound: switch (device['sound']) {
                {'level': final int level, 'muted': final bool isMuted} => (
                  level: level,
                  isMuted: isMuted,
                ),
                _ => null,
              },
              items: [
                if (device['items'] case final List<Object?> items)
                  for (final item in items)
                    if (item case {
                      'id': final String id,
                      'kind': final String kind,
                      'name': final String name,
                    })
                      (
                        id: id,
                        kind: LaunchKind.values.byName(kind),
                        name: name,
                        isPhoto: item['isPhoto'] == true,
                      ),
              ],
            ),
      ];
      _update(message);
    }
  }

  // Працює на ПК: ще раз перевіряє команду, виконує її та звітує.
  Future<void> _onExecute(Object? data) async {
    final controller = systemController;
    if (controller == null) return;
    if (data case {
      'commandId': final String commandId,
      'action': final Object? json,
      'expiresAt': final int expiresAt,
    }) {
      final error = await _guard.run(
        commandId,
        expiresAt,
        () => _execute(controller, DeviceAction.tryParse(json)),
      );
      if (_disposed) return;
      _socket.emit('command:result', {
        'commandId': commandId,
        'ok': error == null,
        'error': ?error,
      });
      _update(
        error == null ? 'Команду виконано' : 'Помилка: ${errorText(error)}',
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
          await hideWidget();
          await controller.openUrl(url);
        case LaunchAction(:final kind, :final id):
          final path = launchItems?.findPath(kind, id);
          if (path == null) return 'item_not_found';
          await hideWidget();
          await controller.launch(kind, path);
        case SlidesAction(:final command):
          await controller.controlSlides(command);
        case MediaAction(:final command):
          await controller.controlMedia(command);
        case VolumeAction(:final level):
          await controller.setVolume(level);
          await _reportSound();
        case MuteAction(:final isMuted):
          await controller.setMuted(isMuted);
          await _reportSound();
        case PowerAction(:final command) when command.stopsPc:
          // Спершу відповідаємо, бо ПК, що заснув, відповісти не зможе.
          _powerTimer?.cancel();
          _powerTimer = Timer(_powerDelay, () => _stopPc(controller, command));
        case PowerAction(:final command):
          await controller.controlPower(command);
        case ShowWidgetAction(widget: null):
          await hideWidget();
        case ShowWidgetAction(:final widget?):
          return await _showWidget(controller, widget);
        case ShowSessionAction():
          return await _showRoom(controller);
        case null:
          return 'invalid_action';
      }
      return null;
    } on SystemActionException catch (exception) {
      return exception.message;
    }
  }

  Future<String?> _showWidget(
    SystemController controller,
    ScreenWidget widget,
  ) async {
    String? photoPath;
    if (widget is PhotoWidget) {
      final photo = launchItems?.items
          .where(
            (item) => item.id == widget.fileId && LaunchItems.isPhoto(item),
          )
          .firstOrNull;
      if (photo == null) return 'item_not_found';
      photoPath = photo.path;
    }
    shownPhotoPath = photoPath;
    shownWidget = widget;
    isRoomShown = false;
    await controller.showScreen(true);
    return null;
  }

  Future<String?> _showRoom(SystemController controller) async {
    if (screenRoom == null) return 'session_not_found';
    shownWidget = null;
    shownPhotoPath = null;
    isRoomShown = true;
    await controller.showScreen(true);
    return null;
  }

  /// Ховає віджет або кімнату за командою або коли його закрили на самому пристрої.
  /// Відкрита програма чи сайт теж прибирає його, бо він поверх усіх вікон.
  Future<void> hideWidget() async {
    if (!isScreenBusy) return;
    shownWidget = null;
    isRoomShown = false;
    shownPhotoPath = null;
    await systemController?.showScreen(false);
    _update(message);
  }

  /// Пульт уже отримав відповідь, тому помилку видно лише на самому ПК.
  Future<void> _stopPc(
    SystemController controller,
    PowerCommand command,
  ) async {
    try {
      await controller.controlPower(command);
    } on SystemActionException catch (exception) {
      _update('Помилка: ${errorText(exception.message)}');
    }
  }

  /// Працює на ПК: повідомляє справжню гучність, щоб пульт показав її.
  Future<void> _reportSound() async {
    final sound = await systemController?.readSound();
    if (sound == null || _disposed || !isOnline) return;
    _socket.emit('device:sound', {
      'level': sound.level,
      'muted': sound.isMuted,
    });
  }

  /// Працює на ПК: повідомляє список без шляхів до файлів.
  void _reportItems() {
    final launchItems = this.launchItems;
    if (launchItems == null || _disposed || !isOnline) return;
    _socket.emit('device:items', {
      'items': [
        for (final item in launchItems.items)
          {
            'id': item.id,
            'kind': item.kind.name,
            'name': item.name,
            'isPhoto': LaunchItems.isPhoto(item),
          },
      ],
    });
  }

  void _onResult(Object? data) {
    switch (data) {
      case {'ok': true}:
        _update(_isStopping ? 'ПК прийняв команду' : 'ПК виконав команду');
      case {'ok': false, 'error': final String error}:
        _update('Помилка: ${errorText(error)}');
    }
  }

  void _setOffline(String text) {
    isOnline = false;
    pcs = [];
    // Поки зв'язку немає, запуск може завершитися. Ті, що тривають,
    // сервер надішле знову після підключення.
    runs.clear();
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
    _retryTimer?.cancel();
    _powerTimer?.cancel();
    launchItems?.removeListener(_reportItems);
    if (isScreenBusy) systemController?.showScreen(false);
    _socket.dispose();
    board.dispose();
    super.dispose();
  }
}
