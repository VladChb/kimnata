import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../session_summary.dart';

/// Минула гра «Вгадай малюнок»: рейтинг і слова кожного раунду.
class DrawingResultsScreen extends StatefulWidget {
  const DrawingResultsScreen({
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
  State<DrawingResultsScreen> createState() => _DrawingResultsScreenState();
}

class _DrawingResultsScreenState extends State<DrawingResultsScreen> {
  /// null, доки результати не завантажено.
  DrawingResult? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final Session(:serverUrl, :token) = widget.session;
    DrawingResult? result;
    String? error;
    try {
      result = await widget.api.loadDrawingResult(
        serverUrl,
        token,
        widget.sessionId,
      );
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final error = _error;
    final titleStyle = Theme.of(context).textTheme.titleLarge;
    return Scaffold(
      appBar: AppBar(title: const Text('Вгадай малюнок')),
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
            ] else if (result == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              Text('Рейтинг', style: titleStyle),
              for (final (:name, :score, :place) in result.participants)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('$place. $name'),
                  trailing: Text('$score'),
                ),
              const SizedBox(height: 24),
              Text('Раунди', style: titleStyle),
              for (final (:drawer, :word, :guessedCount) in result.rounds)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(word),
                  subtitle: Text('Малює: $drawer'),
                  trailing: Text('вгадали: $guessedCount'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
