import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../error_text.dart';
import '../hosted_room.dart';
import '../qr_code.dart';
import '../room_connection.dart';
import 'device_dialogs.dart';

/// Екран ведучого: вхід учасників, питання, відповіді та рейтинг.
/// Стан кімнати зберігає сервер, тому цей екран можна закрити й відкрити знову.
class HostScreen extends StatefulWidget {
  const HostScreen({super.key, required this.connection});

  final RoomConnection connection;

  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> {
  String? _error;

  /// Кімната вже була на екрані. Якщо її немає, то її закрито.
  bool _wasOpen = false;

  Future<void> _send(RoomCommand command) async {
    final room = widget.connection.hostedRoom;
    if (room == null) return;
    final error = await widget.connection.controlRoom(room.id, command);
    if (!mounted) return;
    setState(
      () => _error = error == null ? null : 'Помилка: ${errorText(error)}',
    );
  }

  Future<void> _close(HostedRoom room) async {
    // Після підсумку губити вже нічого.
    if (room.phase != RoomPhase.finished &&
        !await confirmRoomClosing(context)) {
      return;
    }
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
            title: Text(room?.quizName ?? 'Кімната'),
            actions: [
              if (room != null)
                TextButton(
                  onPressed: () => _close(room),
                  child: const Text('Закрити'),
                ),
            ],
          ),
          body: SafeArea(
            child: ListView(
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
          ),
        );
      },
    );
  }

  List<Widget> _buildRoom(HostedRoom room) {
    final question = room.question;
    return [
      if (room.phase == RoomPhase.lobby)
        ..._buildLobby(room)
      else if (question != null)
        ..._buildQuestion(room, question)
      else
        Text('Підсумок', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 24),
      Text(
        'Учасники: ${room.participants.length}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      for (final participant in room.participants)
        _ParticipantTile(participant: participant, phase: room.phase),
    ];
  }

  List<Widget> _buildLobby(HostedRoom room) {
    final server = Uri.parse(widget.connection.serverUrl);
    final isLocal = server.host == 'localhost' || server.host == '127.0.0.1';
    return [
      Center(child: QrCodeView('${server.origin}/?code=${room.code}')),
      const SizedBox(height: 16),
      Text(
        // Дві групи цифр легше прочитати й продиктувати.
        '${room.code.substring(0, 3)} ${room.code.substring(3)}',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.displayMedium,
      ),
      Text(
        'Наведіть камеру на код або відкрийте\n${server.origin}',
        textAlign: TextAlign.center,
      ),
      if (isLocal) ...[
        const SizedBox(height: 16),
        const Text(
          'Цю адресу відкриє лише цей пристрій. Щоб зайшли інші, увійдіть '
          'в застосунок за адресою сервера в мережі, наприклад '
          'http://192.168.0.10:3000.',
          textAlign: TextAlign.center,
        ),
      ],
      const SizedBox(height: 24),
      FilledButton(
        onPressed: room.participants.isEmpty
            ? null
            : () => _send(RoomCommand.next),
        child: const Text('Почати вікторину'),
      ),
    ];
  }

  List<Widget> _buildQuestion(HostedRoom room, HostedQuestion question) {
    final isRevealed = room.phase == RoomPhase.reveal;
    final isLast = question.index + 1 == question.total;
    return [
      Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text('Питання ${question.index + 1} з ${question.total}'),
          ),
          if (!isRevealed) _TimerText(question: question),
        ],
      ),
      const SizedBox(height: 8),
      Text(question.text, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      for (final (index, option) in question.options.indexed)
        _OptionRow(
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
                onPressed: () => _send(
                  question.isPaused ? RoomCommand.resume : RoomCommand.pause,
                ),
                child: Text(question.isPaused ? 'Продовжити' : 'Пауза'),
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

/// Відлік між станами, які надсилає сервер.
class _TimerText extends StatefulWidget {
  const _TimerText({required this.question});

  final HostedQuestion question;

  @override
  State<_TimerText> createState() => _TimerTextState();
}

class _TimerTextState extends State<_TimerText> {
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = '${widget.question.secondsLeft} с';
    return Text(
      widget.question.isPaused ? 'Пауза, $seconds' : seconds,
      style: Theme.of(context).textTheme.headlineSmall,
    );
  }
}

/// Варіант відповіді та частка тих, хто його вибрав.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.text,
    required this.count,
    required this.total,
    required this.isCorrect,
  });

  final String text;
  final int count;
  final int total;
  final bool isCorrect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        spacing: 6,
        children: [
          Row(
            spacing: 12,
            children: [
              if (isCorrect)
                const Icon(
                  Icons.check_circle,
                  semanticLabel: 'Правильна відповідь',
                ),
              Expanded(child: Text(text)),
              Text('$count'),
            ],
          ),
          LinearProgressIndicator(
            value: total == 0 ? 0 : count / total,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({required this.participant, required this.phase});

  final RoomParticipant participant;
  final RoomPhase phase;

  @override
  Widget build(BuildContext context) {
    final isPlaying = phase != RoomPhase.lobby;
    final isAsked = phase == RoomPhase.question || phase == RoomPhase.reveal;
    final status = [
      if (isAsked) participant.hasAnswered ? 'відповідь є' : 'без відповіді',
      if (!participant.isOnline) "немає зв'язку",
    ].join(', ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        isPlaying
            ? '${participant.place}. ${participant.name}'
            : participant.name,
      ),
      subtitle: status.isEmpty ? null : Text(status),
      trailing: isPlaying
          ? Text(
              '${participant.score}',
              style: Theme.of(context).textTheme.titleMedium,
            )
          : null,
    );
  }
}
