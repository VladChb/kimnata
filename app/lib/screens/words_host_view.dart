import 'package:material_ui/material_ui.dart';

import '../hosted_room.dart';
import '../server_url.dart';
import '../word_cloud.dart';
import 'room_invite.dart';

/// Хмара слів на екрані ведучого: слова можна прибирати.
class WordsHostView extends StatelessWidget {
  const WordsHostView({
    super.key,
    required this.room,
    required this.serverUrl,
    required this.onRemove,
    required this.onFinish,
  });

  final HostedWords room;
  final String serverUrl;
  final ValueChanged<CloudWord> onRemove;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (room.words.isEmpty && room.isOpen)
        RoomInvite(code: room.code, serverUrl: serverUrl)
      else
        Text('Код ${roomCodeText(room.code)}'),
      const SizedBox(height: 16),
      Text(room.topic, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      if (room.words.isEmpty)
        Text(
          room.isOpen
              ? 'Тут з\'являться слова учасників.'
              : 'Ніхто не надіслав жодного слова.',
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final word in room.words)
              InputChip(
                label: Text('${word.text} · ${word.count}'),
                deleteButtonTooltipMessage: 'Прибрати «${word.text}»',
                onDeleted: () => onRemove(word),
              ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('Прибране слово більше ніхто не надішле.'),
      ],
      const SizedBox(height: 24),
      if (room.isOpen)
        FilledButton(onPressed: onFinish, child: const Text('Завершити збір'))
      else
        const Text('Збір завершено. Слова збережено в минулих іграх.'),
    ],
  );
}
