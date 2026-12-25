enum QuizCategory {
  geography('Географія'),
  history('Історія'),
  science('Наука'),
  technology('Технології'),
  culture('Культура'),
  other('Інше');

  const QuizCategory(this.label);

  final String label;
}

/// Спільна перевірка питання вікторини й голосування.
/// Повертає null, якщо все гаразд, або підказку.
String? findQuestionProblem(String text, List<String> options) {
  final unique = {for (final option in options) option.toLowerCase()};
  return text.isEmpty
      ? 'Напишіть питання'
      : options.length < QuizQuestion.minOptions
      ? 'Потрібно щонайменше 2 варіанти'
      : unique.length < options.length
      ? 'Варіанти не мають повторюватися'
      : null;
}

class QuizQuestion {
  const QuizQuestion({
    required this.text,
    required this.options,
    required this.correctOption,
    this.explanation = '',
  });

  static const maxTextLength = 300;
  static const maxOptionLength = 100;
  static const maxExplanationLength = 500;
  static const minOptions = 2;
  static const maxOptions = 6;

  final String text;
  final List<String> options;

  /// Номер правильного варіанта, перший має номер 0.
  final int correctOption;

  /// Учасники бачать пояснення після завершення питання.
  final String explanation;

  /// Повертає null, якщо дані не відповідають протоколу.
  static QuizQuestion? tryParse(Object? json) {
    if (json case {
      'text': final String text,
      'options': final List<Object?> items,
      'correctOption': final int correctOption,
      'explanation': final String explanation,
    }) {
      final options = items.whereType<String>().toList();
      if (options.length != items.length) return null;
      if (correctOption < 0 || correctOption >= options.length) return null;
      return QuizQuestion(
        text: text,
        options: options,
        correctOption: correctOption,
        explanation: explanation,
      );
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'text': text,
    'options': options,
    'correctOption': correctOption,
    'explanation': explanation,
  };
}

class Quiz {
  const Quiz({
    this.id,
    required this.name,
    required this.category,
    required this.questions,
  });

  static const maxQuestions = 50;

  /// null, доки вікторину не збережено на сервері.
  final String? id;
  final String name;
  final QuizCategory category;
  final List<QuizQuestion> questions;

  /// Повертає null, якщо хоч одне питання незрозуміле: збереження замінює
  /// вікторину повністю і стерло б його.
  static Quiz? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'category': final String categoryName,
      'questions': final List<Object?> items,
    }) {
      final category = QuizCategory.values.asNameMap()[categoryName];
      final questions = [
        for (final item in items) ?QuizQuestion.tryParse(item),
      ];
      if (category == null || questions.length != items.length) return null;
      return Quiz(id: id, name: name, category: category, questions: questions);
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'name': name,
    'category': category.name,
    'questions': [for (final question in questions) question.toJson()],
  };
}
