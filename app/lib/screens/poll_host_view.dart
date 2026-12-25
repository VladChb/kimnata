import 'package:material_ui/material_ui.dart';

import '../hosted_room.dart';
import '../server_url.dart';
import 'option_result_row.dart';
import 'room_invite.dart';

/// Голосування на екрані ведучого: запрошення, хід і результат.
class PollHostView extends StatelessWidget {
  const PollHostView({
    super.key,
    required this.room,
    required this.serverUrl,
    required this.onCreate,
    required this.onFinish,
  });

  final HostedPoll room;
  final String serverUrl;

  /// Відкриває форму нового голосування.
  final VoidCallback onCreate;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final poll = room.poll;
    if (poll == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 24,
        children: [
          RoomInvite(code: room.code, serverUrl: serverUrl),
          FilledButton(
            onPressed: onCreate,
            child: const Text('Поставити питання'),
          ),
        ],
      );
    }
    final counts = poll.counts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Зайти можна й посеред голосування.
        Text('Код ${roomCodeText(room.code)}'),
        const SizedBox(height: 8),
        Text(poll.text, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        if (counts == null) ...[
          for (final option in poll.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('• $option'),
            ),
          const SizedBox(height: 8),
          Text(
            'Проголосували: ${room.votedCount} з ${room.participants.length}',
          ),
          const Text('Розподіл голосів з\'явиться після завершення.'),
        ] else ...[
          for (final (index, option) in poll.options.indexed)
            OptionResultRow(
              text: option,
              count: counts[index],
              total: poll.total,
            ),
          Text('Голосів: ${poll.total}'),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: poll.isOpen ? onFinish : onCreate,
          child: Text(poll.isOpen ? 'Завершити голосування' : 'Нове питання'),
        ),
      ],
    );
  }
}
