import 'package:material_ui/material_ui.dart';

/// Розмір дошки в її власних одиницях, як і на сервері. Кожен екран
/// масштабує її під себе, тому лінія лягає в те саме місце всюди.
const boardWidth = 1600.0;
const boardHeight = 900.0;

/// Кольори й товщини за номерами, як на сторінці учасника.
const boardColors = [
  Color(0xFF2B1D45),
  Color(0xFFE5484D),
  Color(0xFFF08A24),
  Color(0xFF2E9E5B),
  Color(0xFF3B82F6),
  Color(0xFF8B5CF6),
];
const boardColorNames = [
  'Темний',
  'Червоний',
  'Помаранчевий',
  'Зелений',
  'Синій',
  'Фіолетовий',
];
const boardSizes = [4.0, 10.0, 24.0];
const boardSizeNames = ['Тонка', 'Середня', 'Товста'];

/// Межі сервера: точок в одній частині та в одній лінії.
const maxPointsPerPart = 50;
const maxPointsPerStroke = 2000;
const maxNoteLength = 100;

const boardPaper = Color(0xFFFFF8EE);
const noteBackground = Color(0xFFFFE9A8);

/// sealed: інших видів елементів немає, тому switch перевіряє, що враховано всі.
sealed class BoardItem {
  const BoardItem({required this.id, required this.color});

  /// Номер від сервера. За ним приходять нові точки та скасування.
  final int id;
  final int color;

  static BoardItem? tryParse(Object? json) => switch (json) {
    {
      'kind': 'stroke',
      'id': final int id,
      'color': final int color,
      'size': final int size,
      'points': final List<Object?> points,
    }
        when _isColor(color) && size >= 0 && size < boardSizes.length =>
      BoardStroke(
        id: id,
        color: color,
        size: size,
        points: parsePoints(points),
      ),
    {
      'kind': 'note',
      'id': final int id,
      'color': final int color,
      'point': final Object? point,
      'text': final String text,
    }
        when _isColor(color) =>
      switch (_parsePoint(point)) {
        final point? => BoardNote(
          id: id,
          color: color,
          point: point,
          text: text,
        ),
        null => null,
      },
    _ => null,
  };

  static bool _isColor(int color) => color >= 0 && color < boardColors.length;
}

class BoardStroke extends BoardItem {
  BoardStroke({
    required super.id,
    required super.color,
    required this.size,
    required this.points,
  });

  final int size;

  /// Нові частини додаються сюди, доки людина малює.
  final List<Offset> points;
}

class BoardNote extends BoardItem {
  const BoardNote({
    required super.id,
    required super.color,
    required this.point,
    required this.text,
  });

  /// Лівий верхній кут нотатки.
  final Offset point;
  final String text;
}

/// Точки приходять як [[x, y], ...]. Неправильні пропускаємо.
List<Offset> parsePoints(List<Object?> json) => [
  for (final item in json) ?_parsePoint(item),
];

Offset? _parsePoint(Object? json) => switch (json) {
  [final num x, final num y] => Offset(x.toDouble(), y.toDouble()),
  _ => null,
};

/// Малюнок дошки. Змінюється дуже часто, тому має власне сповіщення:
/// перемальовується лише полотно, а не весь екран.
class Board extends ChangeNotifier {
  /// За порядком появи: пізніші лежать поверх ранніх.
  final List<BoardItem> items = [];

  /// Подія board:snapshot: увесь малюнок після підключення.
  void replace(Object? json) {
    if (json case {'items': final List<Object?> list}) {
      items
        ..clear()
        ..addAll([for (final item in list) ?BoardItem.tryParse(item)]);
      notifyListeners();
    }
  }

  /// Подія board:change: одна зміна.
  void apply(Object? json) {
    switch (json) {
      case {'type': 'add', 'item': final Object? item}:
        final parsed = BoardItem.tryParse(item);
        if (parsed == null) return;
        items.add(parsed);
      case {
        'type': 'points',
        'id': final int id,
        'points': final List<Object?> points,
      }:
        for (final item in items) {
          if (item is BoardStroke && item.id == id) {
            item.points.addAll(parsePoints(points));
          }
        }
      case {'type': 'remove', 'id': final int id}:
        items.removeWhere((item) => item.id == id);
      case {'type': 'clear'}:
        items.clear();
      default:
        return;
    }
    notifyListeners();
  }

  void clear() {
    if (items.isEmpty) return;
    items.clear();
    notifyListeners();
  }

  bool get isEmpty => items.isEmpty;
}

/// Лінія, яку зараз малює ця людина. Її видно ще до відповіді сервера.
typedef DraftStroke = ({int color, int size, List<Offset> points});

/// Малює дошку в одиницях 1600 × 900. Для екрана й для PNG однаково.
class BoardPainter extends CustomPainter {
  BoardPainter(this.board, {this.draft}) : super(repaint: board);

  final Board board;
  final DraftStroke? draft;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / boardWidth, size.height / boardHeight);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, boardWidth, boardHeight),
      Paint()..color = boardPaper,
    );
    for (final item in board.items) {
      if (item is BoardStroke) {
        _drawLine(canvas, item.color, item.size, item.points);
      }
    }
    if (draft case (:final color, :final size, :final points)) {
      _drawLine(canvas, color, size, points);
    }
    // Нотатки завжди поверх ліній, як і на сторінці учасника.
    for (final item in board.items) {
      if (item is BoardNote) _drawNote(canvas, item);
    }
  }

  void _drawLine(Canvas canvas, int color, int size, List<Offset> points) {
    if (points.isEmpty) return;
    final paint = Paint()
      ..color = boardColors[color]
      ..strokeWidth = boardSizes[size]
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Лінію нульової довжини не видно, тому одна точка стає крапкою.
    if (points.length == 1) {
      canvas.drawCircle(
        points.first,
        boardSizes[size] / 2,
        paint..style = PaintingStyle.fill,
      );
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint);
  }

  /// Розміри ті самі, що й на сторінці учасника: шрифт 28, ширина до 320.
  void _drawNote(Canvas canvas, BoardNote note) {
    final text = TextPainter(
      text: TextSpan(
        text: note.text,
        // Малюємо повз віджети, тому шрифт теми сам сюди не потрапляє.
        style: TextStyle(
          fontFamily: 'Rubik',
          color: boardColors[note.color],
          fontSize: 28,
          height: 1.25,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 320 - 24);
    final box = Rect.fromLTWH(
      note.point.dx,
      note.point.dy,
      text.width + 24,
      text.height + 16,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(8)),
      Paint()..color = noteBackground,
    );
    text
      ..paint(canvas, note.point + const Offset(12, 8))
      ..dispose();
  }

  /// Лінію, яку малюють, доповнюють на місці, тому порівняти її з попередньою
  /// не вийде. Перемальовуємо щоразу, коли екран оновився.
  @override
  bool shouldRepaint(BoardPainter oldDelegate) => true;
}
