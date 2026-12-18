import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../last_seen_text.dart';
import '../session_summary.dart';
import 'summary_screen.dart';

/// Зіграні вікторини, найновіші перші.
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

  Future<void> _load() async {
    final Session(:serverUrl, :token) = widget.session;
    String? error;
    List<PastSession>? sessions;
    try {
      sessions = await widget.api.listSessions(serverUrl, token);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      _error = error;
    });
  }

  void _open(PastSession past) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SummaryScreen(
        api: widget.api,
        session: widget.session,
        sessionId: past.id,
      ),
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
                'Тут з\'являться зіграні вікторини та їхні підсумки.',
                textAlign: TextAlign.center,
              ),
            for (final past in sessions ?? const <PastSession>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(past.name),
                subtitle: Text(
                  '${dateTimeText(past.createdAt)} · '
                  'учасників: ${past.participantCount}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(past),
              ),
          ],
        ),
      ),
    );
  }
}
