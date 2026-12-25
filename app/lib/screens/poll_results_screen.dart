import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../poll.dart';
import 'option_result_row.dart';

/// Результати всіх голосувань однієї минулої кімнати.
class PollResultsScreen extends StatefulWidget {
  const PollResultsScreen({
    super.key,
    required this.api,
    required this.session,
    required this.sessionId,
  });

  final ApiClient api;
  final Session session;

  /// Номер минулої кімнати.
  final String sessionId;

  @override
  State<PollResultsScreen> createState() => _PollResultsScreenState();
}

class _PollResultsScreenState extends State<PollResultsScreen> {
  /// null, доки результати не завантажено.
  List<Poll>? _polls;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final Session(:serverUrl, :token) = widget.session;
    List<Poll>? polls;
    String? error;
    try {
      polls = await widget.api.loadPolls(serverUrl, token, widget.sessionId);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    setState(() {
      _polls = polls;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final polls = _polls;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Голосування')),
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
            ] else if (polls == null)
              const Center(child: CircularProgressIndicator()),
            for (final poll in polls ?? const <Poll>[]) ...[
              Text(poll.text, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              for (final (index, option) in poll.options.indexed)
                OptionResultRow(
                  text: option,
                  count: poll.counts?[index] ?? 0,
                  total: poll.total,
                ),
              Text('Голосів: ${poll.total}'),
              const SizedBox(height: 32),
            ],
          ],
        ),
      ),
    );
  }
}
