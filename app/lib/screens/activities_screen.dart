import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../room_connection.dart';
import 'device_dialogs.dart';
import 'host_screen.dart';
import 'quizzes_screen.dart';
import 'session_history_screen.dart';

/// Вибір активності для гостей.
class ActivitiesScreen extends StatefulWidget {
  const ActivitiesScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
  });

  final ApiClient api;
  final Session session;
  final RoomConnection connection;

  @override
  State<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends State<ActivitiesScreen> {
  bool _isOpening = false;
  String? _error;

  Future<void> _push(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  /// Для «Вгадай малюнок» спершу питаємо, скільки разів малює кожен.
  Future<void> _openDrawing() async {
    final laps = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Скільки разів малює кожен?'),
        children: [
          for (final laps in const [1, 2])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(laps),
              child: Text(laps == 1 ? 'Один раз' : 'Двічі'),
            ),
        ],
      ),
    );
    if (laps != null) await _open('drawing', laps: laps);
  }

  Future<void> _openWords() async {
    final topic = await askWordsTopic(context);
    if (topic != null) await _open('words', topic: topic);
  }

  Future<void> _openWheel() async {
    final options = await askWheelOptions(context);
    if (options != null) await _open('wheel', options: options);
  }

  Future<void> _open(
    String activity, {
    int? laps,
    String? topic,
    List<String>? options,
  }) async {
    if (!mounted) return;
    setState(() {
      _isOpening = true;
      _error = null;
    });
    final Session(:serverUrl, :token) = widget.session;
    try {
      await widget.api.openSimpleSession(
        serverUrl,
        token,
        activity,
        laps: laps,
        topic: topic,
        options: options,
      );
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _isOpening = false;
        _error = 'Помилка: ${errorText(exception.code)}';
      });
      return;
    }
    if (!mounted) return;
    // Замінюємо цей екран: «назад» з кімнати веде на головний.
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
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Покликати гостей')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.quiz),
              title: const Text('Вікторина'),
              subtitle: const Text('Питання з таймером, бали та рейтинг'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(
                QuizzesScreen(
                  api: widget.api,
                  session: widget.session,
                  connection: widget.connection,
                  isForGuests: true,
                ),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.how_to_vote),
              title: const Text('Голосування'),
              subtitle: const Text('Хто за що проголосував, не видно'),
              trailing: const Icon(Icons.chevron_right),
              enabled: !_isOpening,
              onTap: () => _open('poll'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.draw),
              title: const Text('Спільна дошка'),
              subtitle: const Text('Малюють усі одночасно'),
              trailing: const Icon(Icons.chevron_right),
              enabled: !_isOpening,
              onTap: () => _open('board'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.brush),
              title: const Text('Вгадай малюнок'),
              subtitle: const Text('Один малює, решта вгадує слово'),
              trailing: const Icon(Icons.chevron_right),
              enabled: !_isOpening,
              onTap: _openDrawing,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cloud),
              title: const Text('Хмара слів'),
              subtitle: const Text('Частіші слова більші на екрані'),
              trailing: const Icon(Icons.chevron_right),
              enabled: !_isOpening,
              onTap: _openWords,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.casino),
              title: const Text('Колесо вибору'),
              subtitle: const Text('Випадковий учасник або варіант'),
              trailing: const Icon(Icons.chevron_right),
              enabled: !_isOpening,
              onTap: _openWheel,
            ),
            if (error != null) Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => _push(
                SessionHistoryScreen(api: widget.api, session: widget.session),
              ),
              child: const Text('Минулі ігри'),
            ),
          ],
        ),
      ),
    );
  }
}
