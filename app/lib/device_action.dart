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
      case {'type': 'slides', 'direction': 'next'} when json.length == 2:
        return const SlidesAction(SlideDirection.next);
      case {'type': 'slides', 'direction': 'previous'} when json.length == 2:
        return const SlidesAction(SlideDirection.previous);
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

enum SlideDirection { next, previous }

class SlidesAction extends DeviceAction {
  const SlidesAction(this.direction);

  final SlideDirection direction;

  @override
  Map<String, Object> toJson() => {
    'type': 'slides',
    'direction': direction.name,
  };
}
