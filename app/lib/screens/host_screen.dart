import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../device_action.dart';
import '../error_text.dart';
import '../hosted_room.dart';
import '../room_connection.dart';
import '../word_cloud.dart';
import 'board_host_view.dart';
import 'device_dialogs.dart';
import 'drawing_host_view.dart';
import 'option_result_row.dart';
import 'poll_form_screen.dart';
import 'poll_host_view.dart';
import 'room_invite.dart';
import 'room_timer_text.dart';
import 'summary_screen.dart';
import 'wheel_host_view.dart';
import 'words_host_view.dart';

/// Екран ведучого: вхід учасників і хід вікторини чи голосування.
/// Стан кімнати зберігає сервер, тому цей екран можна закрити й відкрити знову.
class HostScreen extends StatefulWidget {
  const HostScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
  });

  final ApiClient api;
  final Session session;
  final RoomConnection connection;

  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> {
  String? _error;

  /// Кімната вже була на екрані. Якщо її немає, то її закрито.
  bool _wasOpen = false;

  /// Команду для великого екрана надіслано, показуємо її результат.
  bool _wasShown = false;

  Future<void> _send(RoomCommand command) async {
    final room = widget.connection.hostedRoom;
    if (room == null) return;
    final error = await widget.connection.controlRoom(room.id, command);
    if (!mounted) return;
    setState(
      () => _error = error == null ? null : 'Помилка: ${errorText(error)}',
    );
  }

  Future<void> _removeWord(HostedRoom room, CloudWord word) async {
    final error = await widget.connection.removeWord(room.id, word.text);
    if (!mounted) return;
    setState(
      () => _error = error == null ? null : 'Помилка: ${errorText(error)}',
    );
  }

  /// Питає, на якому пристрої показати або прибрати великий екран.
  Future<void> _chooseScreen() async {
    final pcs = widget.connection.pcs.where((pc) => pc.isOnline).toList();
    final choice = await showDialog<(String, DeviceAction)>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Великий екран'),
        children: [
          if (pcs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Немає пристроїв онлайн. Відкрийте застосунок на ПК або '
                'планшеті та натисніть «Цей ПК» чи «Цей пристрій як екран».',
              ),
            ),
          for (final pc in pcs)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: Text(pc.name),
              onTap: () =>
                  Navigator.of(context)
                      .pop((pc.deviceId, const ShowSessionAction())),
              trailing: IconButton(
                tooltip: 'Прибрати з екрана',
                icon: const Icon(Icons.cancel_presentation),
                onPressed: () =>
                    Navigator.of(context)
                        .pop((pc.deviceId, const ShowWidgetAction(null))),
              ),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final (deviceId, action) = choice;
    setState(() => _wasShown = true);
    await widget.connection.sendAction(deviceId, action);
  }

  void _openSummary(HostedRoom room) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SummaryScreen(
        api: widget.api,
        session: widget.session,
        sessionId: room.id,
      ),
    ),
  );

  Future<void> _createPoll(HostedPoll room) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PollFormScreen(
        onStart: (text, options) =>
            widget.connection.startPoll(room.id, text, options),
      ),
    ),
  );

  Future<void> _close(HostedRoom room) async {
    final warning = switch (room) {
      // Після підсумку губити вже нічого.
      HostedQuiz(phase: RoomPhase.finished) ||
      HostedDrawing(phase: DrawingPhase.finished) ||
      HostedWords(isOpen: false) => null,
      HostedBoard() =>
        'Учасники вийдуть, а малюнок зникне. Збережіть PNG, якщо він потрібен.',
      HostedWords() =>
        'Учасники вийдуть, а слова зникнуть. '
            'Щоб зберегти їх, спершу завершіть збір.',
      HostedWheel() => 'Учасники вийдуть. Результати колеса не зберігаються.',
      HostedQuiz() || HostedPoll() || HostedDrawing() =>
        'Учасники вийдуть. Незавершене питання не збережеться.',
    };
    if (warning != null && !await confirmRoomClosing(context, warning)) return;
    await _send(RoomCommand.close);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final connection = widget.connection;
        final room = connection.hostedRoom;
        if (room != null) _wasOpen = true;
        final error = _error;
        return Scaffold(
          appBar: AppBar(
            title: Text(room?.title ?? 'Кімната'),
            actions: [
              if (room != null)
                TextButton(
                  onPressed: () => _close(room),
                  child: const Text('Закрити'),
                ),
            ],
          ),
          body: SafeArea(
            // На дошці малюють пальцем, тому прокрутки там немає.
            child: switch (room) {
              final HostedBoard room => BoardHostView(
                room: room,
                connection: connection,
                onShowScreen: _chooseScreen,
              ),
              final HostedDrawing room => DrawingHostView(
                room: room,
                board: connection.board,
                serverUrl: connection.serverUrl,
                onCommand: _send,
                onShowScreen: _chooseScreen,
              ),
              _ => ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (!connection.isOnline) ...[
                    Text(connection.message, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                  ],
                  if (room != null)
                    ..._buildRoom(room)
                  else if (_wasOpen)
                    const Text('Кімнату закрито', textAlign: TextAlign.center)
                  else if (connection.isOnline)
                    const Center(child: CircularProgressIndicator()),
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Text(error, textAlign: TextAlign.center),
                  ],
                ],
              ),
            },
          ),
          bottomNavigationBar: room is HostedDrawing && error != null
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(error, textAlign: TextAlign.center),
                )
              : null,
        );
      },
    );
  }

  List<Widget> _buildRoom(HostedRoom room) {
    final people = switch (room) {
      HostedQuiz() => _buildPlayers(room),
      HostedPoll(:final participants, :final poll) => _buildVoters(
        participants,
        isAsked: poll != null,
      ),
      HostedWords(:final participants) => _buildVoters(
        participants,
        isAsked: true,
      ),
      HostedWheel(:final participants) => [
        for (final person in participants)
          _ParticipantTile(title: person.name, isOnline: person.isOnline),
      ],
      HostedBoard() || HostedDrawing() => const <Widget>[],
    };
    return [
      ...switch (room) {
        HostedQuiz() => _buildQuiz(room),
        HostedPoll() => [
          PollHostView(
            room: room,
            serverUrl: widget.connection.serverUrl,
            onCreate: () => _createPoll(room),
            onFinish: () => _send(RoomCommand.reveal),
          ),
        ],
        HostedWords() => [
          WordsHostView(
            room: room,
            serverUrl: widget.connection.serverUrl,
            onRemove: (word) => _removeWord(room, word),
            onFinish: () => _send(RoomCommand.reveal),
          ),
        ],
        HostedWheel() => [
          WheelHostView(
            room: room,
            serverUrl: widget.connection.serverUrl,
            onSpin: () => _send(RoomCommand.next),
          ),
        ],
        // Дошку й гру показують окремі екрани замість цього списку.
        HostedBoard() || HostedDrawing() => const <Widget>[],
      },
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: _chooseScreen,
        child: const Text('Показати на екрані'),
      ),
      if (_wasShown && widget.connection.isOnline) ...[
        const SizedBox(height: 8),
        Text(widget.connection.message, textAlign: TextAlign.center),
      ],
      const SizedBox(height: 24),
      Text(
        'Учасники: ${people.length}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      ...people,
    ];
  }

  List<Widget> _buildPlayers(HostedQuiz room) {
    final phase = room.phase;
    final isPlaying = phase != RoomPhase.lobby;
    final isAsked = phase == RoomPhase.question || phase == RoomPhase.reveal;
    return [
      for (final player in room.participants)
        _ParticipantTile(
          title: isPlaying ? '${player.place}. ${player.name}' : player.name,
          isOnline: player.isOnline,
          hasAnswered: isAsked ? player.hasAnswered : null,
          score: isPlaying ? player.score : null,
        ),
    ];
  }

  List<Widget> _buildVoters(List<PollVoter> voters, {required bool isAsked}) =>
      [
        for (final voter in voters)
          _ParticipantTile(
            title: voter.name,
            isOnline: voter.isOnline,
            hasAnswered: isAsked ? voter.hasVoted : null,
          ),
      ];

  List<Widget> _buildQuiz(HostedQuiz room) {
    final question = room.question;
    return [
      if (room.phase == RoomPhase.lobby) ...[
        RoomInvite(code: room.code, serverUrl: widget.connection.serverUrl),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: room.participants.isEmpty
              ? null
              : () => _send(RoomCommand.next),
          child: const Text('Почати вікторину'),
        ),
      ] else if (question != null)
        ..._buildQuestion(room, question)
      else ...[
        Text(
          'Вікторину завершено',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => _openSummary(room),
          child: const Text('Підсумок групи'),
        ),
      ],
    ];
  }

  List<Widget> _buildQuestion(HostedQuiz room, HostedQuestion question) {
    final isRevealed = room.phase == RoomPhase.reveal;
    final isLast = question.index + 1 == question.total;
    final timer = question.timer;
    final isPaused = timer?.isPaused ?? false;
    return [
      Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text('Питання ${question.index + 1} з ${question.total}'),
          ),
          if (timer != null)
            RoomTimerText(
              timer: timer,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(question.text, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      for (final (index, option) in question.options.indexed)
        OptionResultRow(
          text: option,
          count: question.counts[index],
          total: room.answeredCount,
          // До завершення не показуємо: екран ведучого можуть бачити всі.
          isCorrect: isRevealed && index == question.correctOption,
        ),
      Text('Відповіли: ${room.answeredCount} з ${room.participants.length}'),
      if (isRevealed && question.explanation.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(question.explanation),
      ],
      const SizedBox(height: 24),
      if (isRevealed)
        FilledButton(
          onPressed: () => _send(RoomCommand.next),
          child: Text(isLast ? 'Показати підсумок' : 'Наступне питання'),
        )
      else ...[
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: FilledButton.tonal(
                onPressed: () =>
                    _send(isPaused ? RoomCommand.resume : RoomCommand.pause),
                child: Text(isPaused ? 'Продовжити' : 'Пауза'),
              ),
            ),
            Expanded(
              child: FilledButton.tonal(
                onPressed: () => _send(RoomCommand.extend),
                child: const Text('+15 с'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => _send(RoomCommand.reveal),
          child: const Text('Завершити питання'),
        ),
      ],
    ];
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({
    required this.title,
    required this.isOnline,
    this.hasAnswered,
    this.score,
  });

  final String title;
  final bool isOnline;

  /// null, коли зараз нічого не питають.
  final bool? hasAnswered;

  /// null, якщо балів немає.
  final int? score;

  @override
  Widget build(BuildContext context) {
    final score = this.score;
    final status = [
      if (hasAnswered case final hasAnswered?)
        hasAnswered ? 'відповідь є' : 'без відповіді',
      if (!isOnline) "немає зв'язку",
    ].join(', ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: status.isEmpty ? null : Text(status),
      trailing: score == null
          ? null
          : Text('$score', style: Theme.of(context).textTheme.titleMedium),
    );
  }
}
