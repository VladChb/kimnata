import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../quiz.dart';
import '../quiz_library.dart';
import '../room_connection.dart';
import 'device_dialogs.dart';
import 'quiz_editor_screen.dart';
import 'session_history_screen.dart';
import 'session_start_screen.dart';

/// Вікторини власника та готова бібліотека.
class QuizzesScreen extends StatefulWidget {
  const QuizzesScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
    this.isForGuests = false,
  });

  final ApiClient api;
  final Session session;
  final RoomConnection connection;

  /// true: натискання на вікторину не редагує її, а готує кімнату.
  final bool isForGuests;

  @override
  State<QuizzesScreen> createState() => _QuizzesScreenState();
}

class _QuizzesScreenState extends State<QuizzesScreen> {
  /// null, доки список не завантажено.
  List<Quiz>? _quizzes;
  String? _error;
  bool _wasOnline = false;

  @override
  void initState() {
    super.initState();
    _wasOnline = widget.connection.isOnline;
    widget.connection.addListener(_onConnectionChanged);
    _load();
  }

  /// Зв'язок повернувся: замінюємо збережену копію свіжим списком.
  void _onConnectionChanged() {
    final isOnline = widget.connection.isOnline;
    if (isOnline && !_wasOnline) _load();
    _wasOnline = isOnline;
  }

  @override
  void dispose() {
    widget.connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  /// Виконує [change], якщо вона є, і завантажує свіжий список.
  Future<void> _load([Future<void> Function()? change]) async {
    final Session(:serverUrl, :token) = widget.session;
    String? error;
    try {
      await change?.call();
      _quizzes = await widget.api.listQuizzes(serverUrl, token);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
      if (exception.code == 'server_unavailable' && _quizzes == null) {
        _quizzes = widget.api.cachedQuizzes();
        if (_quizzes != null) error = '$error\n$savedCopyNote';
      }
    }
    if (mounted) setState(() => _error = error);
  }

  Future<void> _edit(Quiz? quiz) async {
    final Session(:serverUrl, :token) = widget.session;
    final isSaved = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => QuizEditorScreen(
          quiz: quiz,
          onSave: (quiz) => widget.api.saveQuiz(serverUrl, token, quiz),
        ),
      ),
    );
    if (isSaved ?? false) await _load();
  }

  Future<void> _host(Quiz quiz) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SessionStartScreen(
        api: widget.api,
        session: widget.session,
        connection: widget.connection,
        quiz: quiz,
      ),
    ),
  );

  Future<void> _copy(String id) {
    final Session(:serverUrl, :token) = widget.session;
    return _load(() => widget.api.copyQuiz(serverUrl, token, id));
  }

  Future<void> _remove(Quiz quiz) async {
    if (!await confirmQuizRemoval(context, quiz.name)) return;
    final Session(:serverUrl, :token) = widget.session;
    await _load(() => widget.api.removeQuiz(serverUrl, token, quiz.id!));
  }

  @override
  Widget build(BuildContext context) {
    final quizzes = _quizzes;
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isForGuests ? 'Виберіть вікторину' : 'Вікторини'),
        actions: [
          IconButton(
            tooltip: 'Минулі ігри',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SessionHistoryScreen(
                  api: widget.api,
                  session: widget.session,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            FilledButton(
              onPressed: () => _edit(null),
              child: const Text('Створити вікторину'),
            ),
            const SizedBox(height: 16),
            if (error != null) ...[
              Text(error, textAlign: TextAlign.center),
              TextButton(
                onPressed: _load,
                child: const Text('Спробувати ще раз'),
              ),
            ] else if (quizzes == null)
              const Center(child: CircularProgressIndicator()),
            if (quizzes != null && quizzes.isEmpty)
              const Text(
                'Тут з\'являться ваші вікторини. Створіть власну '
                'або візьміть готову нижче.',
                textAlign: TextAlign.center,
              ),
            for (final quiz in quizzes ?? const <Quiz>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(quiz.name),
                subtitle: Text(_describe(quiz)),
                onTap: () => widget.isForGuests ? _host(quiz) : _edit(quiz),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Провести',
                      onPressed: () => _host(quiz),
                      icon: const Icon(Icons.play_arrow),
                    ),
                    PopupMenuButton<VoidCallback>(
                      tooltip: 'Ще',
                      onSelected: (action) => action(),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: () => _copy(quiz.id!),
                          child: const Text('Копіювати'),
                        ),
                        PopupMenuItem(
                          value: () => _remove(quiz),
                          child: const Text('Видалити'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            Text(
              'Готові вікторини',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final quiz in quizLibrary)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(quiz.name),
                subtitle: Text(_describe(quiz)),
                trailing: const Icon(Icons.add),
                onTap: () => _edit(quiz),
              ),
          ],
        ),
      ),
    );
  }

  String _describe(Quiz quiz) =>
      '${quiz.category.label} · питань: ${quiz.questions.length}';
}
