import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../error_text.dart';
import '../quiz.dart';
import 'device_dialogs.dart';
import 'quiz_question_screen.dart';

/// Створює або змінює вікторину. Повертає true, якщо її збережено.
class QuizEditorScreen extends StatefulWidget {
  const QuizEditorScreen({
    super.key,
    required this.quiz,
    required this.onSave,
    this.isSuggested = false,
  });

  /// null для нової. Вікторина з бібліотеки має питання, але не має номера.
  final Quiz? quiz;
  final Future<void> Function(Quiz quiz) onSave;

  /// Питання запропонував ШІ. Їх немає ніде, крім цього екрана,
  /// тому попереджаємо про вихід без збереження.
  final bool isSuggested;

  @override
  State<QuizEditorScreen> createState() => _QuizEditorScreenState();
}

class _QuizEditorScreenState extends State<QuizEditorScreen> {
  late final _name = TextEditingController(text: widget.quiz?.name);
  late QuizCategory _category = widget.quiz?.category ?? QuizCategory.other;
  late final List<QuizQuestion> _questions = [...?widget.quiz?.questions];
  late bool _isChanged = widget.isSuggested;
  bool _isSaving = false;
  String? _error;

  void _change(VoidCallback change) => setState(() {
    change();
    _isChanged = true;
    _error = null;
  });

  Future<void> _editQuestion(int? index) async {
    final question = await Navigator.of(context).push(
      MaterialPageRoute<QuizQuestion>(
        builder: (_) => QuizQuestionScreen(
          initial: index == null ? null : _questions[index],
        ),
      ),
    );
    if (question == null || !mounted) return;
    _change(() {
      if (index == null) {
        _questions.add(question);
      } else {
        _questions[index] = question;
      }
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final problem = switch (name.length) {
      0 || > 50 => 'Назва має містити від 1 до 50 символів',
      _ when _questions.isEmpty => 'Додайте хоча б одне питання',
      _ => null,
    };
    if (problem != null) return setState(() => _error = problem);

    setState(() {
      _isSaving = true;
      _error = null;
    });
    String? error;
    try {
      await widget.onSave(
        Quiz(
          id: widget.quiz?.id,
          name: name,
          category: _category,
          questions: _questions,
        ),
      );
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop(true);
    setState(() {
      _isSaving = false;
      _error = error;
    });
  }

  /// Людина натиснула «назад», а зміни ще не збережено.
  Future<void> _leave() async {
    if (_isSaving) return;
    final isConfirmed = await confirmDiscard(context);
    if (isConfirmed && mounted) Navigator.of(context).pop(false);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isChanged,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.quiz?.id == null ? 'Нова вікторина' : 'Зміна вікторини',
          ),
        ),
        body: SafeArea(
          child: ReorderableListView(
            padding: const EdgeInsets.all(24),
            // Власна ручка справа, щоб рядок можна було просто натиснути.
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) =>
                _change(() => _questions.insert(to, _questions.removeAt(from))),
            header: _buildHeader(),
            footer: _buildFooter(),
            children: [
              for (final (index, question) in _questions.indexed)
                _buildQuestion(index, question),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      TextField(
        controller: _name,
        maxLength: 50,
        onChanged: (_) => _change(() {}),
        decoration: const InputDecoration(labelText: 'Назва вікторини'),
      ),
      const Text('Категорія:'),
      DropdownButton<QuizCategory>(
        isExpanded: true,
        value: _category,
        onChanged: (category) =>
            _change(() => _category = category ?? _category),
        items: [
          for (final category in QuizCategory.values)
            DropdownMenuItem(value: category, child: Text(category.label)),
        ],
      ),
      Text('Питання', style: Theme.of(context).textTheme.titleMedium),
    ],
  );

  Widget _buildQuestion(int index, QuizQuestion question) => ListTile(
    key: ObjectKey(question),
    contentPadding: EdgeInsets.zero,
    title: Text('${index + 1}. ${question.text}'),
    subtitle: Text('Відповідь: ${question.options[question.correctOption]}'),
    onTap: () => _editQuestion(index),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Прибрати питання',
          onPressed: () => _change(() => _questions.removeAt(index)),
          icon: const Icon(Icons.delete),
        ),
        ReorderableDragStartListener(
          index: index,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.drag_handle, semanticLabel: 'Перетягнути'),
          ),
        ),
      ],
    ),
  );

  Widget _buildFooter() {
    final error = _error;
    final isFull = _questions.length >= Quiz.maxQuestions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const SizedBox.shrink(),
        OutlinedButton(
          onPressed: isFull ? null : () => _editQuestion(null),
          child: const Text('Додати питання'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: const Text('Зберегти'),
        ),
        if (error != null) Text(error, textAlign: TextAlign.center),
      ],
    );
  }
}
