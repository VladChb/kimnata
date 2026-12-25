/// Слово і скільки учасників його надіслали.
typedef CloudWord = ({String text, int count});

/// Минула хмара слів.
typedef WordsResult = ({String name, List<CloudWord> words});

List<CloudWord> parseWords(Object? json) => [
  if (json case final List<Object?> items)
    for (final item in items)
      if (item case {'text': final String text, 'count': final int count}
          when count > 0)
        (text: text, count: count),
];

/// Наскільки велике слово: 0 — найменше, 1 — найбільше.
/// Якщо всі слова трапились однаково часто, вони однакові.
double wordWeight(int count, List<CloudWord> words) {
  var max = 1;
  for (final word in words) {
    if (word.count > max) max = word.count;
  }
  return max == 1 ? 0.3 : (count - 1) / (max - 1);
}
