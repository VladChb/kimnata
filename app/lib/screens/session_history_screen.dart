import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../last_seen_text.dart';
import '../session_summary.dart';
import 'device_dialogs.dart';
import 'drawing_results_screen.dart';
import 'poll_results_screen.dart';
import 'summary_screen.dart';
import 'words_results_screen.dart';

/// Минулі вікторини, голосування, ігри й хмари слів, найновіші перші.
class SessionHistoryScreen extends StatefulWidget {
  const SessionHistoryScreen({
    super.key,
    required this.api,
    required this.session,
  });

  final ApiClient api;
  final Session session;

  @override
  State<SessionHistoryScreen> createState() => _SessionHistoryScreenState();
}

class _SessionHistoryScreenState extends State<SessionHistoryScreen> {
  /// null, доки список не завантажено.
  List<PastSession>? _sessions;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Виконує [change], якщо вона є, і завантажує свіжий список.
  Future<void> _load([Future<void> Function()? change]) async {
    final Session(:serverUrl, :token) = widget.session;
    String? error;
    try {
      await change?.call();
      _sessions = await widget.api.listSessions(serverUrl, token);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (mounted) setState(() => _error = error);
  }

  Future<void> _remove(PastSession past) async {
    if (!await confirmSessionRemoval(context, past.name)) return;
    final Session(:serverUrl, :token) = widget.session;
    await _load(() => widget.api.removeSession(serverUrl, token, past.id));
  }

  void _open(PastSession past) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => switch (past.activity) {
        'poll' => PollResultsScreen(
          api: widget.api,
          session: widget.session,
          sessionId: past.id,
        ),
        'drawing' => DrawingResultsScreen(
          api: widget.api,
          session: widget.session,
          sessionId: past.id,
        ),
        'words' => WordsResultsScreen(
          api: widget.api,
          session: widget.session,
          sessionId: past.id,
        ),
        _ => SummaryScreen(
          api: widget.api,
          session: widget.session,
          sessionId: past.id,
        ),
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Минулі ігри')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (error != null) ...[
              Text(error, textAlign: TextAlign.center),
              TextButton(
                onPressed: _load,
                child: const Text('Спробувати ще раз'),
              ),
            ] else if (sessions == null)
              const Center(child: CircularProgressIndicator())
            else if (sessions.isEmpty)
              const Text(
                'Тут з\'являться минулі вікторини, голосування й ігри.',
                textAlign: TextAlign.center,
              ),
            for (final past in sessions ?? const <PastSession>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (past.activity) {
                  'poll' => Icons.how_to_vote,
                  'drawing' => Icons.brush,
                  'words' => Icons.cloud,
                  _ => Icons.quiz,
                }),
                title: Text(past.name),
                subtitle: Text(
                  '${dateTimeText(past.createdAt)} · '
                  'учасників: ${past.participantCount}',
                ),
                trailing: IconButton(
                  tooltip: 'Видалити',
                  onPressed: () => _remove(past),
                  icon: const Icon(Icons.delete),
                ),
                onTap: () => _open(past),
              ),
          ],
        ),
      ),
    );
  }
}
