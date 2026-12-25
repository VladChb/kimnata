import 'package:material_ui/material_ui.dart';

import '../board.dart';
import '../hosted_room.dart';
import '../server_url.dart';
import 'board_canvas.dart';
import 'room_invite.dart';
import 'room_timer_text.dart';

/// Екран ведучого у «Вгадай малюнок». Ведучий не малює й до кінця раунду
/// не бачить слова: його екран часто бачить уся група.
class DrawingHostView extends StatelessWidget {
  const DrawingHostView({
    super.key,
    required this.room,
    required this.board,
    required this.serverUrl,
    required this.onCommand,
    required this.onShowScreen,
  });

  final HostedDrawing room;
  final Board board;
  final String serverUrl;
  final void Function(RoomCommand command) onCommand;
  final VoidCallback onShowScreen;

  @override
  Widget build(BuildContext context) {
    final round = room.round;
    return switch (room.phase) {
      DrawingPhase.lobby => _buildLobby(context),
      DrawingPhase.finished => _buildFinished(context),
      DrawingPhase.drawing ||
      DrawingPhase.reveal when round != null => _buildRound(context, round),
      _ => const SizedBox(),
    };
  }

  Widget _buildLobby(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      RoomInvite(code: room.code, serverUrl: serverUrl),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: room.participants.length < 2
            ? null
            : () => onCommand(RoomCommand.next),
        child: const Text('Почати гру'),
      ),
      if (room.participants.length < 2)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Потрібно щонайменше двоє учасників.',
            textAlign: TextAlign.center,
          ),
        ),
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: onShowScreen,
        child: const Text('Показати на екрані'),
      ),
      const SizedBox(height: 24),
      Text(
        'Учасники: ${room.participants.length}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      for (final player in room.participants)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(player.name),
          subtitle: player.isOnline ? null : const Text("немає зв'язку"),
        ),
    ],
  );

  Widget _buildFinished(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text('Гру завершено', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 16),
      ..._buildRanking(context),
    ],
  );

  List<Widget> _buildRanking(BuildContext context) => [
    for (final player in room.participants)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('${player.place}. ${player.name}'),
        subtitle: player.isOnline ? null : const Text("немає зв'язку"),
        trailing: Text(
          '${player.score}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
  ];

  Widget _buildRound(BuildContext context, DrawingRound round) {
    final theme = Theme.of(context).textTheme;
    final isRevealed = room.phase == DrawingPhase.reveal;
    final timer = round.timer;
    final isPaused = timer?.isPaused ?? false;
    final guessers = room.participants.length - 1;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Text(
                  'Раунд ${round.index + 1} з ${round.total}. '
                  'Малює ${round.drawer}',
                ),
              ),
              if (timer != null)
                RoomTimerText(timer: timer, style: theme.headlineSmall),
            ],
          ),
          Text(
            isRevealed
                ? 'Слово: ${round.word ?? ''}. Вгадали: ${round.guessedCount}'
                : 'Вгадали: ${round.guessedCount} з $guessers',
            style: theme.titleLarge,
          ),
          Expanded(
            child: Center(child: BoardCanvas(board: board)),
          ),
          Text(
            'Код ${roomCodeText(room.code)}: зайти можна й посеред гри',
            textAlign: TextAlign.center,
          ),
          if (isRevealed) ...[
            ..._buildRanking(context).take(3),
            FilledButton(
              onPressed: () => onCommand(RoomCommand.next),
              child: Text(
                round.index + 1 >= round.total
                    ? 'Показати підсумок'
                    : 'Наступний раунд',
              ),
            ),
          ] else ...[
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: () => onCommand(
                      isPaused ? RoomCommand.resume : RoomCommand.pause,
                    ),
                    child: Text(isPaused ? 'Продовжити' : 'Пауза'),
                  ),
                ),
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: () => onCommand(RoomCommand.extend),
                    child: const Text('+15 с'),
                  ),
                ),
              ],
            ),
            OutlinedButton(
              onPressed: () => onCommand(RoomCommand.reveal),
              child: const Text('Завершити раунд'),
            ),
          ],
          TextButton(
            onPressed: onShowScreen,
            child: const Text('Показати на екрані'),
          ),
        ],
      ),
    );
  }
}
