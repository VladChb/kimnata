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
