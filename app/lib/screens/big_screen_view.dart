import 'package:material_ui/material_ui.dart';

import '../board.dart';
import '../hosted_room.dart';
import '../poll.dart';
import '../qr_code.dart';
import '../room_colors.dart';
import '../screen_room.dart';
import '../server_url.dart';
import '../wheel_spin.dart';
import '../word_cloud.dart';
import 'board_canvas.dart';
import 'room_timer_text.dart';
import 'wheel_view.dart';

/// Великий екран кімнати: вхід, питання, рейтинг і фігури учасників.
class BigScreenView extends StatelessWidget {
  const BigScreenView({
    super.key,
    required this.room,
    required this.serverUrl,
    required this.board,
  });

  final ScreenRoom room;
  final String serverUrl;

  /// Малюнок спільної дошки. Для інших кімнат порожній.
  final Board board;

  /// Поки на дошці нікого й нічого, показуємо, як зайти.
  /// У грі дошку видно під час раунду та після нього.
  bool get _isDrawing => switch (room) {
    ScreenBoard(:final people) => people.isNotEmpty || !board.isEmpty,
    ScreenDrawing(:final phase, :final round) =>
      round != null &&
          (phase == DrawingPhase.drawing || phase == DrawingPhase.reveal),
    _ => false,
  };

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF2B1D45),
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Усі розміри рахуємо від меншої сторони, тому вигляд однаковий
          // на телефоні й на проєкторі.
          final unit = constraints.biggest.shortestSide / 100;
          return Padding(
            padding: EdgeInsets.all(unit * 4),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: Colors.white, fontSize: unit * 3.6),
              child: Column(
                spacing: unit * 2,
                children: [
                  _buildHeader(unit),
                  if (room case ScreenDrawing(:final round?) when _isDrawing)
                    _buildRound(unit, round),
                  if (_isDrawing)
                    Expanded(
                      child: Center(child: BoardCanvas(board: board)),
                    )
                  else ...[
                    Expanded(
                      child: _ShrinkToFit(
                        child: switch (room) {
                          ScreenBoard() ||
                          ScreenPoll(poll: null) ||
                          ScreenWords(words: []) ||
                          ScreenWheel(spin: null) ||
                          ScreenDrawing(phase: DrawingPhase.lobby) ||
                          ScreenQuiz(
                            phase: RoomPhase.lobby,
                          ) => _buildLobby(unit),
                          final ScreenDrawing drawing => _buildRanking(
                            unit,
                            drawing.top,
                            'Гру завершено',
                          ),
                          ScreenPoll(:final poll?) => _buildPoll(unit, poll),
                          ScreenWords(:final words) => _buildWords(unit, words),
                          ScreenWheel(:final items, :final spin?) =>
                            _buildWheel(unit, items, spin),
                          final ScreenQuiz quiz
                              when quiz.phase == RoomPhase.finished =>
                            _buildRanking(
                              unit,
                              quiz.top,
                              'Вікторину завершено',
                            ),
                          final ScreenQuiz quiz => _buildQuestion(unit, quiz),
                        },
                      ),
                    ),
                    SizedBox(
                      height: constraints.maxHeight * 0.2,
                      child: _ShrinkToFit(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: unit * 2,
                          runSpacing: unit,
                          children: [
                            for (final (index, person) in room.people.indexed)
                              _Person(
                                person: person,
                                color:
                                    optionColors[index % optionColors.length],
                                isHandUp: person.hasAnswered && _isAsking,
                                unit: unit,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  /// Руки підняті лише доти, доки приймаємо відповіді.
  bool get _isAsking => switch (room) {
    ScreenQuiz(:final phase) => phase == RoomPhase.question,
    ScreenPoll(:final poll) => poll?.isOpen ?? false,
    ScreenBoard() || ScreenWheel() => false,
    ScreenDrawing(:final phase) => phase == DrawingPhase.drawing,
    ScreenWords(:final isOpen) => isOpen,
  };

  /// На початку код уже є великими цифрами, а після фіналу він не потрібен.
  bool get _hasSmallCode => switch (room) {
    ScreenQuiz(:final phase) =>
      phase == RoomPhase.question || phase == RoomPhase.reveal,
    ScreenPoll(:final poll) => poll != null,
    ScreenBoard() || ScreenDrawing() => _isDrawing,
    ScreenWords(:final words) => words.isNotEmpty,
    ScreenWheel(:final spin) => spin != null,
  };

  /// Код видно й під час гри, бо зайти можна до останнього питання.
  Widget _buildHeader(double unit) => Row(
    spacing: unit * 4,
    children: [
      Expanded(
        child: Text(room.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      if (_hasSmallCode) Text('Код ${roomCodeText(room.code)}'),
    ],
  );

  Widget _buildLobby(double unit) => Column(
    spacing: unit * 2,
    children: [
      QrCodeView(guestPageUrl(serverUrl, room.code), size: unit * 38),
      Text(
        roomCodeText(room.code),
        style: TextStyle(fontSize: unit * 11, fontWeight: FontWeight.w600),
      ),
      Text(
        isThisDeviceOnly(serverUrl)
            ? thisDeviceOnlyHint
            : 'Наведіть камеру на код або відкрийте ${guestPageUrl(serverUrl)}',
        textAlign: TextAlign.center,
      ),
      Text('Учасники: ${room.people.length}'),
    ],
  );

  /// Хто малює, скільки лишилося часу, а після раунду — слово.
  Widget _buildRound(double unit, DrawingRound round) {
    final timer = round.timer;
    final word = round.word;
    final drawing = room as ScreenDrawing;
    return Row(
      spacing: unit * 3,
      children: [
        Expanded(
          child: Text(
            word == null
                ? 'Малює ${round.drawer}. Вгадали: ${round.guessedCount}'
                : 'Це було слово: $word',
            style: TextStyle(fontSize: unit * 5, fontWeight: FontWeight.w600),
          ),
        ),
        if (word != null && drawing.top.isNotEmpty)
          Text(
            [
              for (final (:name, :score, :place) in drawing.top.take(3))
                '$place. $name: $score',
            ].join('   '),
          ),
        if (timer != null)
          RoomTimerText(
            timer: timer,
            style: TextStyle(fontSize: unit * 6, fontWeight: FontWeight.w600),
          ),
      ],
    );
  }

  /// Що частіше слово, то воно більше.
  Widget _buildWords(double unit, List<CloudWord> words) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: unit * 3,
    runSpacing: unit,
    children: [
      for (final (index, word) in words.indexed)
        Text(
          word.text,
          style: TextStyle(
            color: optionColors[index % optionColors.length],
            fontSize: unit * (4 + 9 * wordWeight(word.count, words)),
            fontWeight: FontWeight.w600,
          ),
        ),
    ],
  );

  Widget _buildWheel(double unit, List<String> items, WheelSpin spin) =>
      WheelView(
        items: items,
        spin: spin,
        size: unit * 56,
        resultStyle: TextStyle(fontSize: unit * 6, fontWeight: FontWeight.w600),
      );

  Widget _buildPoll(double unit, Poll poll) {
    final counts = poll.counts;
    final votedCount = room.people.where((p) => p.hasAnswered).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: unit * 2.5,
      children: [
        Text(
          poll.text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: unit * 6, fontWeight: FontWeight.w600),
        ),
        for (final (index, option) in poll.options.indexed)
          if (counts == null)
            _Option(
              text: option,
              color: optionColors[index % optionColors.length],
              count: null,
              isCorrect: false,
              unit: unit,
            )
          else
            _PollBar(
              text: option,
              color: optionColors[index % optionColors.length],
              count: counts[index],
              total: poll.total,
              unit: unit,
            ),
        Text(
          counts == null
              ? 'Проголосували: $votedCount з ${room.people.length}'
              : 'Голосів: ${poll.total}',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildQuestion(double unit, ScreenQuiz room) {
    final question = room.question;
    if (question == null) return const SizedBox();
    final timer = question.timer;
    final result = question.result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: unit * 2.5,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Питання ${question.index + 1} з ${question.total}'),
            ),
            if (timer != null)
              RoomTimerText(
                timer: timer,
                style: TextStyle(
                  fontSize: unit * 7,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        Text(
          question.text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: unit * 6, fontWeight: FontWeight.w600),
        ),
        for (final (index, option) in question.options.indexed)
          _Option(
            text: option,
            color: optionColors[index % optionColors.length],
            count: result?.counts[index],
            isCorrect: result?.correctOption == index,
            unit: unit,
          ),
        if (result != null && result.explanation.isNotEmpty)
          Text(result.explanation, textAlign: TextAlign.center),
        if (result != null && room.top.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: unit * 4,
            children: [
              for (final (:name, :score, :place) in room.top)
                Text('$place. $name: $score'),
            ],
          ),
      ],
    );
  }

  /// [emptyTitle]: якщо ведучий сховав імена, рейтингу немає.
  Widget _buildRanking(double unit, List<RankedName> top, String emptyTitle) =>
      Column(
        spacing: unit * 2,
        children: [
          Text(
            top.isEmpty ? emptyTitle : 'Переможці',
            style: TextStyle(fontSize: unit * 8, fontWeight: FontWeight.w600),
          ),
          for (final (index, (:name, :score, :place)) in top.indexed)
            Container(
              width: unit * 80,
              padding: EdgeInsets.symmetric(
                horizontal: unit * 3,
                vertical: unit * 1.5,
              ),
              decoration: BoxDecoration(
                color: optionColors[index % optionColors.length],
                borderRadius: BorderRadius.circular(unit * 3),
              ),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: inkColor,
                  fontSize: unit * (place == 1 ? 6 : 4.5),
                  fontWeight: FontWeight.w600,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('$place. $name')),
                    Text('$score'),
                  ],
                ),
              ),
            ),
        ],
      );
}

/// Зменшує вміст, якщо він не вміщується у висоту: питання може бути
/// довгим, а учасників до ста.
class _ShrinkToFit extends StatelessWidget {
  const _ShrinkToFit({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(width: constraints.maxWidth, child: child),
    ),
  );
}

class _Option extends StatelessWidget {
  const _Option({
    required this.text,
    required this.color,
    required this.count,
    required this.isCorrect,
    required this.unit,
  });

  final String text;
  final Color color;

  /// null, доки питання не завершено.
  final int? count;
  final bool isCorrect;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final count = this.count;
    return Opacity(
      opacity: count == null || isCorrect ? 1 : 0.5,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: unit * 3,
          vertical: unit * 1.8,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(unit * 3),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: inkColor,
            fontSize: unit * 4.2,
            fontWeight: FontWeight.w600,
          ),
          child: Row(
            spacing: unit * 2,
            children: [
              // Позначка потрібна й тим, хто не розрізняє кольорів.
              if (isCorrect)
                Icon(
                  Icons.check_circle,
                  color: inkColor,
                  size: unit * 5,
                  semanticLabel: 'Правильна відповідь',
                ),
              Expanded(child: Text(text)),
              if (count != null) Text('$count'),
            ],
          ),
        ),
      ),
    );
  }
}

/// Результат одного варіанта голосування зі смугою.
class _PollBar extends StatelessWidget {
  const _PollBar({
    required this.text,
    required this.color,
    required this.count,
    required this.total,
    required this.unit,
  });

  final String text;
  final Color color;
  final int count;
  final int total;
  final double unit;

  @override
  Widget build(BuildContext context) => Column(
    spacing: unit,
    children: [
      DefaultTextStyle.merge(
        style: TextStyle(fontSize: unit * 4.2, fontWeight: FontWeight.w600),
        child: Row(
          spacing: unit * 2,
          children: [
            Expanded(child: Text(text)),
            Text('$count'),
          ],
        ),
      ),
      LinearProgressIndicator(
        value: total == 0 ? 0 : count / total,
        minHeight: unit * 4,
        color: color,
        backgroundColor: const Color(0xFF4A2F6E),
        borderRadius: BorderRadius.circular(unit * 2),
      ),
    ],
  );
}

/// Намальована фігура учасника з іменем.
class _Person extends StatelessWidget {
  const _Person({
    required this.person,
    required this.color,
    required this.isHandUp,
    required this.unit,
  });

  final ScreenPerson person;
  final Color color;
  final bool isHandUp;
  final double unit;

  @override
  Widget build(BuildContext context) => Semantics(
    label: isHandUp ? 'відповідь є' : null,
    child: SizedBox(
      width: unit * 15,
      child: Column(
        children: [
          CustomPaint(
            size: Size(unit * 10, unit * 10),
            painter: _PersonPainter(color, isHandUp: isHandUp),
          ),
          if (person.name case final name?)
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: unit * 2.6),
            ),
        ],
      ),
    ),
  );
}

class _PersonPainter extends CustomPainter {
  const _PersonPainter(this.color, {required this.isHandUp});

  final Color color;
  final bool isHandUp;

  @override
  void paint(Canvas canvas, Size size) {
    // Малюємо в полі 100 × 100, а потім масштабуємо.
    canvas.scale(size.width / 100, size.height / 100);
    final fill = Paint()..color = color;
    final arm = Paint()
      ..color = color
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(50, 30), 18, fill);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(26, 52, 48, 48),
        topLeft: const Radius.circular(22),
        topRight: const Radius.circular(22),
      ),
      fill,
    );
    canvas.drawLine(
      const Offset(72, 66),
      isHandUp ? const Offset(88, 18) : const Offset(84, 92),
      arm,
    );
    final eye = Paint()..color = inkColor;
    canvas.drawCircle(const Offset(43, 29), 2.6, eye);
    canvas.drawCircle(const Offset(57, 29), 2.6, eye);
  }

  @override
  bool shouldRepaint(_PersonPainter oldDelegate) =>
      color != oldDelegate.color || isHandUp != oldDelegate.isHandUp;
}
