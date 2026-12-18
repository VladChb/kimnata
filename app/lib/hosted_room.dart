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

class HostedQuestion {
  HostedQuestion({
    required this.index,
    required this.total,
    required this.text,
    required this.options,
    required this.correctOption,
    required this.explanation,
    required this.counts,
    required this.remainingMs,
    required this.isPaused,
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

  /// Скільки часу лишалося, коли сервер надіслав стан.
  /// null, коли питання вже завершено.
  final int? remainingMs;
  final bool isPaused;

  /// Час від отримання стану. Годинники сервера й телефона можуть
  /// відрізнятися, тому рахуємо лише власний проміжок.
  final _age = Stopwatch()..start();

  int get secondsLeft {
    final remainingMs = this.remainingMs;
    if (remainingMs == null) return 0;
    final left = remainingMs - (isPaused ? 0 : _age.elapsedMilliseconds);
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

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
      final (remainingMs, isPaused) = switch (timer) {
        {'remainingMs': final int ms, 'paused': final bool paused} => (
          ms,
          paused,
        ),
        _ => (null, false),
      };
      return HostedQuestion(
        index: index,
        total: total,
        text: text,
        options: options,
        correctOption: correctOption,
        explanation: explanation,
        counts: counts,
        remainingMs: remainingMs,
        isPaused: isPaused,
      );
    }
    return null;
  }
}

/// Кімната, яку веде власник. Сервер щоразу надсилає її стан цілком.
class HostedRoom {
  const HostedRoom({
    required this.id,
    required this.code,
    required this.quizName,
    required this.phase,
    required this.participants,
    required this.question,
  });

  final String id;

  /// 6 цифр, за якими заходять учасники.
  final String code;
  final String quizName;
  final RoomPhase phase;

  /// За спаданням балів.
  final List<RoomParticipant> participants;

  /// null до першого питання та після останнього.
  final HostedQuestion? question;

  int get answeredCount => participants.where((p) => p.hasAnswered).length;

  /// Повертає null, якщо кімнати немає або дані не відповідають протоколу.
  static HostedRoom? tryParse(Object? json) {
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
      return HostedRoom(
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
