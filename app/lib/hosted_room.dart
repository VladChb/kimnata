import 'poll.dart';

enum RoomPhase { lobby, question, reveal, finished }

/// Команди ведучого. Назва збігається з протоколом.
enum RoomCommand { next, pause, resume, extend, reveal, close }

/// Налаштування, з якими відкривають кімнату.
typedef RoomSettings = ({
  int questionCount,
  int secondsPerQuestion,
  bool shuffleQuestions,
  bool shuffleOptions,
  bool showNames,
});

typedef RoomParticipant = ({
  String name,
  int score,
  int place,
  bool isOnline,
  bool hasAnswered,
});

/// Час на відповідь. Сервер надсилає, скільки лишилося.
class RoomTimer {
  RoomTimer({required this.remainingMs, required this.isPaused});

  final int remainingMs;
  final bool isPaused;

  /// Час від отримання стану. Годинники сервера й телефона можуть
  /// відрізнятися, тому рахуємо лише власний проміжок.
  final _age = Stopwatch()..start();

  int get secondsLeft {
    final left = remainingMs - (isPaused ? 0 : _age.elapsedMilliseconds);
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  static RoomTimer? tryParse(Object? json) => switch (json) {
    {'remainingMs': final int ms, 'paused': final bool isPaused} => RoomTimer(
      remainingMs: ms,
      isPaused: isPaused,
    ),
    _ => null,
  };
}

class HostedQuestion {
  const HostedQuestion({
    required this.index,
    required this.total,
    required this.text,
    required this.options,
    required this.correctOption,
    required this.explanation,
    required this.counts,
    required this.timer,
  });

  /// Перше питання має номер 0.
  final int index;
  final int total;
  final String text;
  final List<String> options;
  final int correctOption;
  final String explanation;

  /// Скільки учасників вибрали кожен варіант.
  final List<int> counts;

  /// null, коли питання вже завершено.
  final RoomTimer? timer;

  static HostedQuestion? tryParse(Object? json) {
    if (json case {
      'index': final int index,
      'total': final int total,
      'text': final String text,
      'options': final List<Object?> optionItems,
      'correctOption': final int correctOption,
      'explanation': final String explanation,
      'counts': final List<Object?> countItems,
      'timer': final Object? timer,
    }) {
      final options = optionItems.whereType<String>().toList();
      final counts = countItems.whereType<int>().toList();
      if (options.length != optionItems.length) return null;
      if (counts.length != options.length) return null;
      return HostedQuestion(
        index: index,
        total: total,
        text: text,
        options: options,
        correctOption: correctOption,
        explanation: explanation,
        counts: counts,
        timer: RoomTimer.tryParse(timer),
      );
    }
    return null;
  }
}

typedef PollVoter = ({String name, bool isOnline, bool hasVoted});

/// Кімната, яку веде власник. Сервер щоразу надсилає її стан цілком.
/// sealed: нащадки лише в цьому файлі, тому switch перевіряє, що враховано всі.
sealed class HostedRoom {
  const HostedRoom({required this.id, required this.code});

  final String id;

  /// 6 цифр, за якими заходять учасники.
  final String code;

  String get title;

  /// Повертає null, якщо кімнати немає або дані не відповідають протоколу.
  static HostedRoom? tryParse(Object? json) => switch (json) {
    {'activity': 'quiz'} => HostedQuiz.tryParse(json),
    {'activity': 'poll'} => HostedPoll.tryParse(json),
    {'activity': 'board'} => HostedBoard.tryParse(json),
    {'activity': 'drawing'} => HostedDrawing.tryParse(json),
    _ => null,
  };
}

enum DrawingPhase { lobby, drawing, reveal, finished }

/// Раунд «Вгадай малюнок». Слово [word] ведучий отримує лише після раунду,
/// бо його екран часто бачить уся група.
typedef DrawingRound = ({
  int index,
  int total,
  String drawer,
  RoomTimer? timer,
  String? word,
  int guessedCount,
});

DrawingRound? parseDrawingRound(Object? json) {
  if (json case {
    'index': final int index,
    'total': final int total,
    'drawer': final String drawer,
    'timer': final Object? timer,
    'word': final String? word,
    'guessedCount': final int guessedCount,
  }) {
    return (
      index: index,
      total: total,
      drawer: drawer,
      timer: RoomTimer.tryParse(timer),
      word: word,
      guessedCount: guessedCount,
    );
  }
  return null;
}

typedef DrawingPlayer = ({
  String name,
  int score,
  int place,
  bool isOnline,
  bool hasGuessed,
  bool isDrawer,
});

/// «Вгадай малюнок». Малюнок приходить окремо, у RoomConnection.board.
class HostedDrawing extends HostedRoom {
  const HostedDrawing({
    required super.id,
    required super.code,
    required this.phase,
    required this.participants,
    required this.round,
  });

  final DrawingPhase phase;

  /// За спаданням балів.
  final List<DrawingPlayer> participants;

  /// null до першого раунду та після останнього.
  final DrawingRound? round;

  @override
  String get title => 'Вгадай малюнок';

  static HostedDrawing? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'code': final String code,
      'phase': final String phaseName,
      'participants': final List<Object?> participants,
      'round': final Object? round,
    }) {
      final phase = DrawingPhase.values.asNameMap()[phaseName];
      if (phase == null) return null;
      return HostedDrawing(
        id: id,
        code: code,
        phase: phase,
        participants: [
          for (final item in participants)
            if (item case {
              'name': final String name,
              'score': final int score,
              'place': final int place,
              'online': final bool isOnline,
              'hasAnswered': final bool hasGuessed,
              'isDrawer': final bool isDrawer,
            })
              (
                name: name,
                score: score,
                place: place,
                isOnline: isOnline,
                hasGuessed: hasGuessed,
                isDrawer: isDrawer,
              ),
        ],
        round: parseDrawingRound(round),
      );
    }
    return null;
  }
}

typedef BoardPerson = ({String name, bool isOnline});

/// Спільна дошка. Сам малюнок приходить окремо, у RoomConnection.board.
class HostedBoard extends HostedRoom {
  const HostedBoard({
    required super.id,
    required super.code,
    required this.participants,
  });

  final List<BoardPerson> participants;

  @override
  String get title => 'Спільна дошка';

  static HostedBoard? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'code': final String code,
      'participants': final List<Object?> participants,
    }) {
      return HostedBoard(
        id: id,
        code: code,
        participants: [
          for (final item in participants)
            if (item case {'name': final String name, 'online': final bool on})
              (name: name, isOnline: on),
        ],
      );
    }
    return null;
  }
}

class HostedPoll extends HostedRoom {
  const HostedPoll({
    required super.id,
    required super.code,
    required this.participants,
    required this.poll,
  });

  final List<PollVoter> participants;

  /// Останнє голосування. null, доки ведучий не поставив першого питання.
  final Poll? poll;

  @override
  String get title => 'Голосування';

  int get votedCount => participants.where((p) => p.hasVoted).length;

  static HostedPoll? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'code': final String code,
      'participants': final List<Object?> participants,
      'poll': final Object? poll,
    }) {
      return HostedPoll(
        id: id,
        code: code,
        participants: [
          for (final item in participants)
            if (item case {
              'name': final String name,
              'online': final bool isOnline,
              'hasAnswered': final bool hasVoted,
            })
              (name: name, isOnline: isOnline, hasVoted: hasVoted),
        ],
        poll: Poll.tryParse(poll),
      );
    }
    return null;
  }
}

class HostedQuiz extends HostedRoom {
  const HostedQuiz({
    required super.id,
    required super.code,
    required this.quizName,
    required this.phase,
    required this.participants,
    required this.question,
  });

  final String quizName;
  final RoomPhase phase;

  /// За спаданням балів.
  final List<RoomParticipant> participants;

  /// null до першого питання та після останнього.
  final HostedQuestion? question;

  @override
  String get title => quizName;

  int get answeredCount => participants.where((p) => p.hasAnswered).length;

  static HostedQuiz? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'code': final String code,
      'quizName': final String quizName,
      'phase': final String phaseName,
      'participants': final List<Object?> participants,
      'question': final Object? question,
    }) {
      final phase = RoomPhase.values.asNameMap()[phaseName];
      if (phase == null) return null;
      return HostedQuiz(
        id: id,
        code: code,
        quizName: quizName,
        phase: phase,
        participants: [
          for (final item in participants)
            if (item case {
              'name': final String name,
              'score': final int score,
              'place': final int place,
              'online': final bool isOnline,
              'hasAnswered': final bool hasAnswered,
            })
              (
                name: name,
                score: score,
                place: place,
                isOnline: isOnline,
                hasAnswered: hasAnswered,
              ),
        ],
        question: HostedQuestion.tryParse(question),
      );
    }
    return null;
  }
}
