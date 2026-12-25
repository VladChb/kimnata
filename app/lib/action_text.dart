import 'device_action.dart';
import 'room_connection.dart';
import 'screen_widget.dart';

/// Описує дію словами. [items] — список програм і файлів цього ПК.
String actionText(DeviceAction action, List<RemoteItem> items) =>
    switch (action) {
      OpenUrlAction(:final url) => 'Відкрити сайт $url',
      LaunchAction(:final kind, :final id) => _launchText(kind, id, items),
      SlidesAction(:final command) => switch (command) {
        SlideCommand.next => 'Слайд вперед',
        SlideCommand.previous => 'Слайд назад',
        SlideCommand.black => 'Чорний екран',
      },
      MediaAction(:final command) => switch (command) {
        MediaCommand.playPause => 'Пауза або відтворення',
        MediaCommand.next => 'Наступний трек',
        MediaCommand.previous => 'Попередній трек',
      },
      VolumeAction(:final level) => 'Гучність $level',
      MuteAction(isMuted: true) => 'Вимкнути звук',
      MuteAction(isMuted: false) => 'Увімкнути звук',
      PowerAction(:final command) => switch (command) {
        PowerCommand.lock => 'Заблокувати',
        PowerCommand.sleep => 'Сон',
        PowerCommand.shutdown => 'Вимкнути ПК',
      },
      ShowSessionAction() => 'Показати кімнату',
      ShowWidgetAction(:final widget) => switch (widget) {
        null => 'Сховати віджет',
        ClockWidget() => 'Показати годинник',
        TimerWidget(:final seconds) =>
          'Показати таймер на ${(seconds / 60).ceil()} хв',
        CalendarWidget() => 'Показати календар',
        WeatherWidget(:final city) => 'Показати погоду: $city',
        PhotoWidget(:final fileId) => _photoText(fileId, items),
      },
    };

String _launchText(LaunchKind kind, String id, List<RemoteItem> items) {
  for (final item in items) {
    if (item.id == id && item.kind == kind) return 'Відкрити «${item.name}»';
  }
  // Назву знає лише сам ПК: він офлайн або запис уже прибрали.
  return switch (kind) {
    LaunchKind.app => 'Відкрити програму (назва невідома)',
    LaunchKind.file => 'Відкрити файл (назва невідома)',
  };
}

String _photoText(String fileId, List<RemoteItem> items) {
  final photo = items.where((item) => item.id == fileId).firstOrNull;
  return photo == null
      ? 'Показати фото (назва невідома)'
      : 'Показати фото «${photo.name}»';
}
