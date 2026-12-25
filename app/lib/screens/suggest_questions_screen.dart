import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../error_text.dart';
import '../quiz.dart';

/// Просить ШІ-помічника запропонувати питання. Повертає вікторину,
/// яку ще не збережено: спершу людина перевіряє її в редакторі.
class SuggestQuestionsScreen extends StatefulWidget {
  const SuggestQuestionsScreen({super.key, required this.onSuggest});

  final Future<List<QuizQuestion>> Function(String topic, int count) onSuggest;

  @override
  State<SuggestQuestionsScreen> createState() => _SuggestQuestionsScreenState();
}

class _SuggestQuestionsScreenState extends State<SuggestQuestionsScreen> {
  final _topic = TextEditingController();
  int _count = 5;
  bool _isWaiting = false;
  String? _error;

  Future<void> _ask() async {
    final topic = _topic.text.trim();
    if (topic.isEmpty) return setState(() => _error = 'Напишіть тему');
    setState(() {
      _isWaiting = true;
      _error = null;
    });
    String? error;
    List<QuizQuestion> questions = const [];
    try {
      questions = await widget.onSuggest(topic, _count);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    if (error == null) {
      return Navigator.of(context).pop(
        Quiz(
          // Назва вікторини коротша за тему.
          name: topic.length > 50 ? topic.substring(0, 50).trim() : topic,
          category: QuizCategory.other,
          questions: questions,
        ),
      );
    }
    setState(() {
      _isWaiting = false;
      _error = error;
    });
  }

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Питання від ШІ')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextField(
              controller: _topic,
              maxLength: 200,
              enabled: !_isWaiting,
              decoration: const InputDecoration(
                labelText: 'Тема',
                hintText: 'Наприклад, річки України',
              ),
            ),
            const SizedBox(height: 16),
            const Text('Скільки питань'),
            DropdownButton<int>(
              isExpanded: true,
              value: _count,
              onChanged: _isWaiting
                  ? null
                  : (count) => setState(() => _count = count ?? _count),
              items: [
                for (final count in const [3, 5, 10])
                  DropdownMenuItem(value: count, child: Text('$count')),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Тему отримає сервіс Claude від Anthropic, тому не пишіть '
              'у ній особистих даних. ШІ може помилятися: перевірте '
              'правильні відповіді перед збереженням.',
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _isWaiting ? null : _ask,
              child: Text(_isWaiting ? 'Чекаємо відповіді…' : 'Запропонувати'),
            ),
            if (_isWaiting) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            if (error != null) ...[
              const SizedBox(height: 16),
              Text(error, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}
