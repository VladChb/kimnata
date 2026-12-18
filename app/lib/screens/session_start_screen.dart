import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../quiz.dart';
import '../room_connection.dart';
import 'host_screen.dart';

/// Налаштування перед тим, як відкрити кімнату з вікториною.
class SessionStartScreen extends StatefulWidget {
  const SessionStartScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
    required this.quiz,
  });

  final ApiClient api;
  final Session session;
  final RoomConnection connection;
  final Quiz quiz;

  @override
  State<SessionStartScreen> createState() => _SessionStartScreenState();
}

class _SessionStartScreenState extends State<SessionStartScreen> {
  static const _times = [10, 15, 20, 30, 45, 60, 90, 120];

  late int _questionCount = widget.quiz.questions.length;
  int _seconds = 20;
  bool _shuffleQuestions = false;
  bool _shuffleOptions = false;
  bool _showNames = true;
  bool _isOpening = false;
  String? _error;

  Future<void> _open() async {
    setState(() {
      _isOpening = true;
      _error = null;
    });
    final Session(:serverUrl, :token) = widget.session;
    try {
      await widget.api.openSession(serverUrl, token, widget.quiz.id!, (
        questionCount: _questionCount,
        secondsPerQuestion: _seconds,
        shuffleQuestions: _shuffleQuestions,
        shuffleOptions: _shuffleOptions,
        showNames: _showNames,
      ));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _isOpening = false;
        _error = 'Помилка: ${errorText(exception.code)}';
      });
      return;
    }
    if (!mounted) return;
    // Замінюємо цей екран: «назад» з кімнати веде до списку вікторин.
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => HostScreen(
          api: widget.api,
          session: widget.session,
          connection: widget.connection,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.quiz.questions.length;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: Text(widget.quiz.name)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('Питань: $_questionCount з $total'),
            if (total > 1)
              Slider(
                value: _questionCount.toDouble(),
                min: 1,
                max: total.toDouble(),
                divisions: total - 1,
                label: '$_questionCount',
                onChanged: (value) =>
                    setState(() => _questionCount = value.round()),
              ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _seconds,
              decoration: const InputDecoration(
                labelText: 'Час на відповідь',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final time in _times)
                  DropdownMenuItem(value: time, child: Text('$time с')),
              ],
              onChanged: (value) => setState(() => _seconds = value!),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Перемішати питання'),
              value: _shuffleQuestions,
              onChanged: (value) => setState(() => _shuffleQuestions = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Перемішати варіанти'),
              value: _shuffleOptions,
              onChanged: (value) => setState(() => _shuffleOptions = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Імена в рейтингу'),
              subtitle: const Text(
                'Якщо вимкнути, учасник бачить лише своє місце',
              ),
              value: _showNames,
              onChanged: (value) => setState(() => _showNames = value),
            ),
            const SizedBox(height: 16),
            if (error != null) ...[
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 16),
            ],
            FilledButton(
              onPressed: _isOpening ? null : _open,
              child: const Text('Відкрити кімнату'),
            ),
          ],
        ),
      ),
    );
  }
}
