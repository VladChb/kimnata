import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../word_cloud.dart';
import 'option_result_row.dart';

/// Слова минулої хмари, найчастіші перші.
class WordsResultsScreen extends StatefulWidget {
  const WordsResultsScreen({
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
  State<WordsResultsScreen> createState() => _WordsResultsScreenState();
}

class _WordsResultsScreenState extends State<WordsResultsScreen> {
  /// null, доки слова не завантажено.
  WordsResult? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final Session(:serverUrl, :token) = widget.session;
    WordsResult? result;
    String? error;
    try {
      result = await widget.api.loadWords(serverUrl, token, widget.sessionId);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Хмара слів')),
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
              Text(result.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if (result.words.isEmpty)
                const Text('Ніхто не надіслав жодного слова.'),
              for (final word in result.words)
                OptionResultRow(
                  text: word.text,
                  count: word.count,
                  // Слова вже йдуть від найчастішого.
                  total: result.words.first.count,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
