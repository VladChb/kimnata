import 'screen_widget.dart';

/// Дія, яку ПК може виконати. `sealed` означає, що всі варіанти описані
/// в цьому файлі, тому компілятор перевірить, що `switch` охоплює їх усі.
sealed class DeviceAction {
  const DeviceAction();

  Map<String, Object> toJson();

  /// Повертає null, якщо дія не входить до дозволеного переліку.
  static DeviceAction? tryParse(Object? json) {
    switch (json) {
      case {'type': 'open_url', 'url': final String url} when json.length == 2:
        return OpenUrlAction.tryCreate(url);
      case {'type': 'slides', 'command': final String code}
          when json.length == 2:
        // asNameMap() дає словник «назва → значення enum».
        final command = SlideCommand.values.asNameMap()[code];
        return command == null ? null : SlidesAction(command);
      case {'type': 'media', 'command': final String code}
          when json.length == 2:
        for (final command in MediaCommand.values) {
          if (command.code == code) return MediaAction(command);
        }
        return null;
      // `int` відхиляє дробові числа й текст.
      case {'type': 'set_volume', 'level': final int level}
          when json.length == 2 && level >= 0 && level <= 100:
        return VolumeAction(level);
      case {'type': 'mute', 'muted': final bool isMuted} when json.length == 2:
        return MuteAction(isMuted);
      case {'type': 'power', 'command': final String code}
          when json.length == 2:
        final command = PowerCommand.values.asNameMap()[code];
        return command == null ? null : PowerAction(command);
      case {'type': 'open_app', 'appId': final String id} when json.length == 2:
        return LaunchAction(LaunchKind.app, id);
      case {'type': 'open_file', 'fileId': final String id}
          when json.length == 2:
        return LaunchAction(LaunchKind.file, id);
      case {
            'type': 'show_widget',
            'widget': {'kind': 'none'} && final Map<Object?, Object?> widget,
          }
          when json.length == 2 && widget.length == 1:
        return const ShowWidgetAction(null);
      case {'type': 'show_widget', 'widget': final Object? widgetJson}
          when json.length == 2:
        final widget = ScreenWidget.tryParse(widgetJson);
        return widget == null ? null : ShowWidgetAction(widget);
      case {'type': 'show_session'} when json.length == 1:
        return const ShowSessionAction();
      default:
        return null;
    }
  }
}

class OpenUrlAction extends DeviceAction {
  const OpenUrlAction._(this.url);

  final Uri url;

  static OpenUrlAction? tryCreate(String text) {
    final url = Uri.tryParse(text);
    if (url == null || text.length > 2048 || url.host.isEmpty) return null;
    if (url.scheme != 'http' && url.scheme != 'https') return null;
    return OpenUrlAction._(url);
  }

  @override
  Map<String, Object> toJson() => {'type': 'open_url', 'url': url.toString()};
}

/// [black] робить екран чорним, а повторна команда повертає слайд.
enum SlideCommand { next, previous, black }

class SlidesAction extends DeviceAction {
  const SlidesAction(this.command);

  final SlideCommand command;

  @override
  Map<String, Object> toJson() => {'type': 'slides', 'command': command.name};
}

enum MediaCommand {
  playPause('play_pause'),
  next('next'),
  previous('previous');

  const MediaCommand(this.code);

  /// Назва команди в протоколі.
  final String code;
}

class MediaAction extends DeviceAction {
  const MediaAction(this.command);

  final MediaCommand command;

  @override
  Map<String, Object> toJson() => {'type': 'media', 'command': command.code};
}

class VolumeAction extends DeviceAction {
  const VolumeAction(this.level);

  /// Від 0 до 100.
  final int level;

  @override
  Map<String, Object> toJson() => {'type': 'set_volume', 'level': level};
}

/// Каже «вимкнути» або «увімкнути», а не «перемкнути»: так результат
/// не залежить від того, що було раніше.
class MuteAction extends DeviceAction {
  const MuteAction(this.isMuted);

  final bool isMuted;

  @override
  Map<String, Object> toJson() => {'type': 'mute', 'muted': isMuted};
}

enum LaunchKind { app, file }

/// Відкриває програму або файл зі списку, складеного на самому ПК.
class LaunchAction extends DeviceAction {
  const LaunchAction(this.kind, this.id);

  final LaunchKind kind;

  /// Номер запису в списку. Шлях знає лише ПК.
  final String id;

  @override
  Map<String, Object> toJson() => switch (kind) {
    LaunchKind.app => {'type': 'open_app', 'appId': id},
    LaunchKind.file => {'type': 'open_file', 'fileId': id},
  };
}

enum PowerCommand {
  lock,
  sleep,
  shutdown;

  /// Після сну й вимкнення ПК зникає з мережі, тому такі команди
  /// потребують підтвердження, а ПК відповідає до їх виконання.
  bool get stopsPc => this != lock;
}

class PowerAction extends DeviceAction {
  const PowerAction(this.command);

  final PowerCommand command;

  @override
  Map<String, Object> toJson() => {'type': 'power', 'command': command.name};
}

/// Показує віджет на весь екран пристрою.
class ShowWidgetAction extends DeviceAction {
  const ShowWidgetAction(this.widget);

  /// null ховає віджет.
  final ScreenWidget? widget;

  @override
  Map<String, Object> toJson() => {
    'type': 'show_widget',
    'widget': widget?.toJson() ?? {'kind': 'none'},
  };
}

/// Показує великий екран кімнати. Власник має лише одну відкриту кімнату,
/// тому її номер не потрібен.
class ShowSessionAction extends DeviceAction {
  const ShowSessionAction();

  @override
  Map<String, Object> toJson() => {'type': 'show_session'};
}
