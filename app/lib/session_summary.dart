import 'screen_room.dart';

/// Рядок у списку минулих ігор.
typedef PastSession = ({
  String id,
  String name,

  /// quiz, poll, drawing або words. Дошка й колесо в минулі ігри не потрапляють.
  String activity,
  DateTime createdAt,
  int participantCount,
});

PastSession? parsePastSession(Object? json) {
  if (json case {
    'id': final String id,
    'activity': final String activity,
    'name': final String name,
    'createdAt': final String createdAtText,
    'participantCount': final int participantCount,
  }) {
    final createdAt = DateTime.tryParse(createdAtText);
    if (createdAt == null) return null;
    return (
      id: id,
      name: name,
      activity: activity,
      createdAt: createdAt.toLocal(),
      participantCount: participantCount,
    );
  }
  return null;
}

typedef DrawingResultRound = ({String drawer, String word, int guessedCount});

/// Минула гра «Вгадай малюнок»: рейтинг і раунди.
typedef DrawingResult = ({
  List<RankedName> participants,
  List<DrawingResultRound> rounds,
});

DrawingResult? parseDrawingResult(Object? json) {
  if (json case {
    'participants': final Object? participants,
    'rounds': final List<Object?> rounds,
  }) {
    return (
      participants: parseRanking(participants),
      rounds: [
        for (final item in rounds)
          if (item case {
            'drawer': final String drawer,
            'word': final String word,
            'guessedCount': final int guessedCount,
          })
            (drawer: drawer, word: word, guessedCount: guessedCount),
      ],
    );
  }
  return null;
}

typedef SummaryQuestion = ({
  String text,
  String correctAnswer,

  /// Скільки учасників відповіли правильно.
  int correctCount,
});

/// Підсумок групи після вікторини.
class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.participants,
    required this.questions,
  });

  final String id;
  final String name;
  final DateTime createdAt;

  /// Від найкращого результату.
  final List<RankedName> participants;

  /// У тому порядку, в якому їх ставили.
  final List<SummaryQuestion> questions;

  /// Від найважчого: на нього правильно відповіло найменше людей.
  List<SummaryQuestion> get hardestFirst =>
      [...questions]..sort((a, b) => a.correctCount.compareTo(b.correctCount));

  /// Частка правильних відповідей від усіх можливих, у відсотках.
  int get correctPercent {
    final possible = participants.length * questions.length;
    if (possible == 0) return 0;
    final correct = questions.fold(0, (sum, q) => sum + q.correctCount);
    return (correct * 100 / possible).round();
  }

  /// Назва файлу без знаків, які забороняє Windows.
  String get fileName {
    final safeName = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
    final day = createdAt.toIso8601String().substring(0, 10);
    return '$safeName $day.csv'.trim();
  }

  static SessionSummary? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'createdAt': final String createdAtText,
      'participants': final Object? participants,
      'questions': final List<Object?> questions,
    }) {
      final createdAt = DateTime.tryParse(createdAtText);
      if (createdAt == null) return null;
      return SessionSummary(
        id: id,
        name: name,
        createdAt: createdAt.toLocal(),
        participants: parseRanking(participants),
        questions: [
          for (final item in questions)
            if (item case {
              'text': final String text,
              'correctAnswer': final String correctAnswer,
              'correctCount': final int correctCount,
            })
              (
                text: text,
                correctAnswer: correctAnswer,
                correctCount: correctCount,
              ),
        ],
      );
    }
    return null;
  }
}
