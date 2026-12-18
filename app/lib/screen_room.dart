import 'hosted_room.dart';

/// Рядок рейтингу.
typedef RankedName = ({String name, int score, int place});

List<RankedName> parseRanking(Object? json) => [
  if (json case final List<Object?> items)
    for (final item in items)
      if (item case {
        'name': final String name,
        'score': final int score,
        'place': final int place,
      })
        (name: name, score: score, place: place),
];

/// Фігура внизу великого екрана. Ім'я null, якщо ведучий сховав імена.
typedef ScreenPerson = ({String? name, bool hasAnswered});

/// Правильна відповідь. Сервер надсилає її лише після завершення питання.
typedef ScreenResult = ({
  int correctOption,
  String explanation,
  List<int> counts,
});

typedef ScreenQuestion = ({
  int index,
  int total,
  String text,
  List<String> options,
  RoomTimer? timer,
  ScreenResult? result,
});

/// Кімната на великому екрані. Його бачать усі, тому даних менше,
/// ніж у ведучого.
class ScreenRoom {
  const ScreenRoom({
    required this.code,
    required this.quizName,
    required this.phase,
    required this.people,
    required this.question,
    required this.top,
  });

  final String code;
  final String quizName;
  final RoomPhase phase;
  final List<ScreenPerson> people;
  final ScreenQuestion? question;
  final List<RankedName> top;

  /// Повертає null, якщо кімнати немає або дані не відповідають протоколу.
  static ScreenRoom? tryParse(Object? json) {
    if (json case {
      'code': final String code,
      'quizName': final String quizName,
      'phase': final String phaseName,
      'people': final List<Object?> people,
      'question': final Object? question,
    }) {
      final phase = RoomPhase.values.asNameMap()[phaseName];
      if (phase == null || code.length != 6) return null;
      return ScreenRoom(
        code: code,
        quizName: quizName,
        phase: phase,
        people: [
          for (final item in people)
            if (item case {
              'name': final String? name,
              'hasAnswered': final bool hasAnswered,
            })
              (name: name, hasAnswered: hasAnswered),
        ],
        question: _parseQuestion(question),
        top: parseRanking(json['top']),
      );
    }
    return null;
  }

  static ScreenQuestion? _parseQuestion(Object? json) {
    if (json case {
      'index': final int index,
      'total': final int total,
      'text': final String text,
      'options': final List<Object?> options,
      'timer': final Object? timer,
      'result': final Object? result,
    }) {
      return (
        index: index,
        total: total,
        text: text,
        options: options.whereType<String>().toList(),
        timer: RoomTimer.tryParse(timer),
        result: switch (result) {
          {
            'correctOption': final int correctOption,
            'explanation': final String explanation,
            'counts': final List<Object?> counts,
          }
              when counts.length == options.length =>
            (
              correctOption: correctOption,
              explanation: explanation,
              counts: counts.whereType<int>().toList(),
            ),
          _ => null,
        },
      );
    }
    return null;
  }
}
