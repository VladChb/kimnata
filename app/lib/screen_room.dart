import 'hosted_room.dart';
import 'poll.dart';
import 'wheel_spin.dart';
import 'word_cloud.dart';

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
sealed class ScreenRoom {
  const ScreenRoom({required this.code, required this.people});

  final String code;
  final List<ScreenPerson> people;

  String get title;

  /// Повертає null, якщо кімнати немає або дані не відповідають протоколу.
  static ScreenRoom? tryParse(Object? json) => switch (json) {
    {'activity': 'quiz'} => ScreenQuiz.tryParse(json),
    {'activity': 'poll'} => ScreenPoll.tryParse(json),
    {'activity': 'board'} => ScreenBoard.tryParse(json),
    {'activity': 'drawing'} => ScreenDrawing.tryParse(json),
    {'activity': 'words'} => ScreenWords.tryParse(json),
    {'activity': 'wheel'} => ScreenWheel.tryParse(json),
    _ => null,
  };

  static List<ScreenPerson> _parsePeople(List<Object?> people) => [
    for (final item in people)
      if (item case {
        'name': final String? name,
        'hasAnswered': final bool hasAnswered,
      })
        (name: name, hasAnswered: hasAnswered),
  ];
}

/// Дошка на великому екрані. Малюнок приходить окремо, у RoomConnection.board.
class ScreenBoard extends ScreenRoom {
  const ScreenBoard({required super.code, required super.people});

  @override
  String get title => 'Спільна дошка';

  static ScreenBoard? tryParse(Object? json) {
    if (json
        case {'code': final String code, 'people': final List<Object?> people}
        when code.length == 6) {
      return ScreenBoard(code: code, people: ScreenRoom._parsePeople(people));
    }
    return null;
  }
}

/// «Вгадай малюнок» на великому екрані. Слова до кінця раунду тут немає.
class ScreenDrawing extends ScreenRoom {
  const ScreenDrawing({
    required super.code,
    required super.people,
    required this.phase,
    required this.round,
    required this.top,
  });

  final DrawingPhase phase;
  final DrawingRound? round;
  final List<RankedName> top;

  @override
  String get title => 'Вгадай малюнок';

  static ScreenDrawing? tryParse(Object? json) {
    if (json
        case {
          'code': final String code,
          'phase': final String phaseName,
          'people': final List<Object?> people,
          'round': final Object? round,
        }
        when code.length == 6) {
      final phase = DrawingPhase.values.asNameMap()[phaseName];
      if (phase == null) return null;
      return ScreenDrawing(
        code: code,
        people: ScreenRoom._parsePeople(people),
        phase: phase,
        round: parseDrawingRound(round),
        top: parseRanking(json['top']),
      );
    }
    return null;
  }
}

class ScreenWords extends ScreenRoom {
  const ScreenWords({
    required super.code,
    required super.people,
    required this.topic,
    required this.isOpen,
    required this.words,
  });

  final String topic;
  final bool isOpen;

  /// Найчастіші перші.
  final List<CloudWord> words;

  @override
  String get title => topic;

  static ScreenWords? tryParse(Object? json) {
    if (json
        case {
          'code': final String code,
          'people': final List<Object?> people,
          'topic': final String topic,
          'isOpen': final bool isOpen,
          'words': final Object? words,
        }
        when code.length == 6) {
      return ScreenWords(
        code: code,
        people: ScreenRoom._parsePeople(people),
        topic: topic,
        isOpen: isOpen,
        words: parseWords(words),
      );
    }
    return null;
  }
}

class ScreenWheel extends ScreenRoom {
  const ScreenWheel({
    required super.code,
    required super.people,
    required this.items,
    required this.spin,
  });

  final List<String> items;
  final WheelSpin? spin;

  @override
  String get title => 'Колесо вибору';

  static ScreenWheel? tryParse(Object? json) {
    if (json
        case {
          'code': final String code,
          'people': final List<Object?> people,
          'items': final List<Object?> items,
          'spin': final Object? spin,
        }
        when code.length == 6) {
      return ScreenWheel(
        code: code,
        people: ScreenRoom._parsePeople(people),
        items: items.whereType<String>().toList(),
        spin: WheelSpin.tryParse(spin),
      );
    }
    return null;
  }
}

class ScreenPoll extends ScreenRoom {
  const ScreenPoll({
    required super.code,
    required super.people,
    required this.poll,
  });

  final Poll? poll;

  @override
  String get title => 'Голосування';

  static ScreenPoll? tryParse(Object? json) {
    if (json
        case {
          'code': final String code,
          'people': final List<Object?> people,
          'poll': final Object? poll,
        }
        when code.length == 6) {
      return ScreenPoll(
        code: code,
        people: ScreenRoom._parsePeople(people),
        poll: Poll.tryParse(poll),
      );
    }
    return null;
  }
}

class ScreenQuiz extends ScreenRoom {
  const ScreenQuiz({
    required super.code,
    required super.people,
    required this.quizName,
    required this.phase,
    required this.question,
    required this.top,
  });

  final String quizName;
  final RoomPhase phase;
  final ScreenQuestion? question;
  final List<RankedName> top;

  @override
  String get title => quizName;

  static ScreenQuiz? tryParse(Object? json) {
    if (json case {
      'code': final String code,
      'quizName': final String quizName,
      'phase': final String phaseName,
      'people': final List<Object?> people,
      'question': final Object? question,
    }) {
      final phase = RoomPhase.values.asNameMap()[phaseName];
      if (phase == null || code.length != 6) return null;
      return ScreenQuiz(
        code: code,
        quizName: quizName,
        phase: phase,
        people: ScreenRoom._parsePeople(people),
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
