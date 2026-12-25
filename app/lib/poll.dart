/// Одне голосування: поточне в кімнаті або завершене зі списку минулих.
class Poll {
  const Poll({required this.text, required this.options, required this.counts});

  final String text;
  final List<String> options;

  /// Скільки голосів отримав кожен варіант. null, доки голосування відкрите:
  /// розподілу до завершення не бачить ніхто.
  final List<int>? counts;

  bool get isOpen => counts == null;

  int get total => counts?.fold(0, (sum, count) => sum! + count) ?? 0;

  /// Повертає null, якщо дані не відповідають протоколу.
  static Poll? tryParse(Object? json) {
    if (json case {
      'text': final String text,
      'options': final List<Object?> optionItems,
      'counts': final List<Object?>? countItems,
    }) {
      final options = optionItems.whereType<String>().toList();
      final counts = countItems?.whereType<int>().toList();
      if (options.length != optionItems.length) return null;
      if (counts != null && counts.length != options.length) return null;
      return Poll(text: text, options: options, counts: counts);
    }
    return null;
  }
}
