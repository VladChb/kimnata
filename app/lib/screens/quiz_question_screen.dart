import 'package:material_ui/material_ui.dart';

import '../quiz.dart';
import 'device_dialogs.dart';

/// Створює або змінює одне питання. Повертає його після «Готово».
class QuizQuestionScreen extends StatefulWidget {
  const QuizQuestionScreen({super.key, this.initial});

  final QuizQuestion? initial;

  @override
  State<QuizQuestionScreen> createState() => _QuizQuestionScreenState();
}

class _QuizQuestionScreenState extends State<QuizQuestionScreen> {
  late final _text = TextEditingController(text: widget.initial?.text);
  late final _explanation = TextEditingController(
    text: widget.initial?.explanation,
  );
  late final List<TextEditingController> _options = [
    for (final option in widget.initial?.options ?? const ['', '', '', ''])
      TextEditingController(text: option),
  ];

  /// Поле з правильною відповіддю, а не його номер: номер змінився б,
  /// коли прибрати варіант перед ним.
  late TextEditingController? _correct = switch (widget.initial) {
    null => null,
    final question => _options[question.correctOption],
  };
  bool _isChanged = false;
  String? _error;

  void _change(VoidCallback change) => setState(() {
    change();
    _isChanged = true;
    _error = null;
  });

  void _removeOption(TextEditingController option) {
    _change(() {
      _options.remove(option);
      if (_correct == option) _correct = null;
    });
    // Поле ще намальоване, тому звільняємо його після наступного кадру.
    WidgetsBinding.instance.addPostFrameCallback((_) => option.dispose());
  }

  void _finish() {
    final text = _text.text.trim();
    // Порожні поля просто пропускаємо, щоб їх не треба було прибирати.
    final filled = [
      for (final option in _options)
        if (option.text.trim().isNotEmpty) option,
    ];
    final options = [for (final option in filled) option.text.trim()];
    final correctOption = filled.indexWhere((option) => option == _correct);
    final unique = {for (final option in options) option.toLowerCase()};

    final problem = text.isEmpty
        ? 'Напишіть питання'
        : options.length < QuizQuestion.minOptions
        ? 'Потрібно щонайменше 2 варіанти'
        : unique.length < options.length
        ? 'Варіанти не мають повторюватися'
        : correctOption < 0
        ? 'Позначте правильну відповідь'
        : null;
    if (problem != null) return setState(() => _error = problem);

    Navigator.of(context).pop(
      QuizQuestion(
        text: text,
        options: options,
        correctOption: correctOption,
        explanation: _explanation.text.trim(),
      ),
    );
  }

  Future<void> _leave() async {
    final isConfirmed = await confirmDiscard(context);
    if (isConfirmed && mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    for (final controller in [_text, _explanation, ..._options]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return PopScope(
      canPop: !_isChanged,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.initial == null ? 'Нове питання' : 'Зміна питання',
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                TextField(
                  controller: _text,
                  maxLength: QuizQuestion.maxTextLength,
                  // Поле росте разом із текстом.
                  minLines: 1,
                  maxLines: 4,
                  onChanged: (_) => _change(() {}),
                  decoration: const InputDecoration(labelText: 'Питання'),
                ),
                const Text('Варіанти. Позначте правильний:'),
                RadioGroup<TextEditingController>(
                  groupValue: _correct,
                  onChanged: (option) => _change(() => _correct = option),
                  child: Column(
                    children: [
                      for (final (index, option) in _options.indexed)
                        _buildOption(index, option),
                    ],
                  ),
                ),
                if (_options.length < QuizQuestion.maxOptions)
                  OutlinedButton(
                    onPressed: () =>
                        _change(() => _options.add(TextEditingController())),
                    child: const Text('Додати варіант'),
                  ),
                TextField(
                  controller: _explanation,
                  maxLength: QuizQuestion.maxExplanationLength,
                  minLines: 1,
                  maxLines: 5,
                  onChanged: (_) => _change(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Пояснення (необов\'язково)',
                    helperText: 'Учасники побачать його після відповіді',
                  ),
                ),
                FilledButton(onPressed: _finish, child: const Text('Готово')),
                if (error != null) Text(error, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOption(int index, TextEditingController option) => Row(
    key: ObjectKey(option),
    children: [
      Radio<TextEditingController>(value: option),
      Expanded(
        child: TextField(
          controller: option,
          maxLength: QuizQuestion.maxOptionLength,
          onChanged: (_) => _change(() {}),
          decoration: InputDecoration(
            labelText: 'Варіант ${index + 1}',
            // Лічильник під кожним варіантом лише заважав би.
            counterText: '',
          ),
        ),
      ),
      if (_options.length > QuizQuestion.minOptions)
        IconButton(
          tooltip: 'Прибрати варіант ${index + 1}',
          onPressed: () => _removeOption(option),
          icon: const Icon(Icons.close),
        ),
    ],
  );
}
