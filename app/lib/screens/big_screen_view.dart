import 'package:material_ui/material_ui.dart';

import '../hosted_room.dart';
import '../qr_code.dart';
import '../screen_room.dart';
import '../server_url.dart';
import 'room_timer_text.dart';

const _ink = Color(0xFF1B1030);

/// Кольори варіантів ті самі, що й на сторінці учасника.
const _colors = [
  Color(0xFFF0765A),
  Color(0xFFFFC04D),
  Color(0xFF7CC3E3),
  Color(0xFFCFC4E8),
  Color(0xFFFFE9D2),
  Color(0xFFFFC58F),
];

/// Великий екран кімнати: вхід, питання, рейтинг і фігури учасників.
class BigScreenView extends StatelessWidget {
  const BigScreenView({super.key, required this.room, required this.serverUrl});

  final ScreenRoom room;
  final String serverUrl;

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
                  Expanded(
                    child: _ShrinkToFit(
                      child: switch (room.phase) {
                        RoomPhase.lobby => _buildLobby(unit),
                        RoomPhase.finished => _buildWinners(unit),
                        _ => _buildQuestion(unit),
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
                              color: _colors[index % _colors.length],
                              // Рука піднята лише під час питання.
                              isHandUp:
                                  person.hasAnswered &&
                                  room.phase == RoomPhase.question,
                              unit: unit,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  /// Код видно й під час гри, бо зайти можна до останнього питання.
  Widget _buildHeader(double unit) => Row(
    spacing: unit * 4,
    children: [
      Expanded(
        child: Text(
          room.quizName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      if (room.phase == RoomPhase.question || room.phase == RoomPhase.reveal)
        Text('Код ${roomCodeText(room.code)}'),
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

  Widget _buildQuestion(double unit) {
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
            color: _colors[index % _colors.length],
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

  Widget _buildWinners(double unit) => Column(
    spacing: unit * 2,
    children: [
      Text(
        room.top.isEmpty ? 'Вікторину завершено' : 'Переможці',
        style: TextStyle(fontSize: unit * 8, fontWeight: FontWeight.w600),
      ),
      for (final (index, (:name, :score, :place)) in room.top.indexed)
        Container(
          width: unit * 80,
          padding: EdgeInsets.symmetric(
            horizontal: unit * 3,
            vertical: unit * 1.5,
          ),
          decoration: BoxDecoration(
            color: _colors[index % _colors.length],
            borderRadius: BorderRadius.circular(unit * 3),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: _ink,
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
            color: _ink,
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
                  color: _ink,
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
    final eye = Paint()..color = _ink;
    canvas.drawCircle(const Offset(43, 29), 2.6, eye);
    canvas.drawCircle(const Offset(57, 29), 2.6, eye);
  }

  @override
  bool shouldRepaint(_PersonPainter oldDelegate) =>
      color != oldDelegate.color || isHandUp != oldDelegate.isHandUp;
}
