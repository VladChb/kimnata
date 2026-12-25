import 'package:material_ui/material_ui.dart';

import '../error_text.dart';
import '../quiz.dart';

/// Нове голосування: питання та варіанти. Після початку закривається сам.
class PollFormScreen extends StatefulWidget {
  const PollFormScreen({super.key, required this.onStart});

  /// Повертає null, якщо голосування почалося, або код помилки.
  final Future<String?> Function(String text, List<String> options) onStart;

  @override
  State<PollFormScreen> createState() => _PollFormScreenState();
}

class _PollFormScreenState extends State<PollFormScreen> {
  final _text = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  bool _isStarting = false;
  String? _error;

  void _removeOption(TextEditingController option) {
    setState(() => _options.remove(option));
    // Поле ще намальоване, тому звільняємо його після наступного кадру.
    WidgetsBinding.instance.addPostFrameCallback((_) => option.dispose());
  }

  Future<void> _start() async {
    final text = _text.text.trim();
    // Порожні поля просто пропускаємо, щоб їх не треба було прибирати.
    final options = [
      for (final option in _options)
        if (option.text.trim().isNotEmpty) option.text.trim(),
    ];
    final problem = findQuestionProblem(text, options);
    if (problem != null) return setState(() => _error = problem);

    setState(() {
      _isStarting = true;
      _error = null;
    });
    final error = await widget.onStart(text, options);
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop();
    // Форма лишається відкритою, щоб не писати все знову.
    setState(() {
      _isStarting = false;
      _error = 'Помилка: ${errorText(error)}';
    });
  }

  @override
  void dispose() {
    for (final controller in [_text, ..._options]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Нове голосування')),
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
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Питання'),
              ),
              for (final (index, option) in _options.indexed)
                Row(
                  key: ObjectKey(option),
                  children: [
                    Expanded(
                      child: TextField(
                        controller: option,
                        maxLength: QuizQuestion.maxOptionLength,
                        decoration: InputDecoration(
                          labelText: 'Варіант ${index + 1}',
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
                ),
              if (_options.length < QuizQuestion.maxOptions)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _options.add(TextEditingController())),
                  child: const Text('Додати варіант'),
                ),
              FilledButton(
                onPressed: _isStarting ? null : _start,
                child: const Text('Почати голосування'),
              ),
              if (error != null) Text(error, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
