import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../board.dart';

/// Дошка 16:9. Без [onStart] вона лише показує малюнок, як великий екран.
class BoardCanvas extends StatefulWidget {
  const BoardCanvas({
    super.key,
    required this.board,
    this.color = 0,
    this.size = 0,
    this.onStart,
    this.onPoints,
    this.onEnd,
    this.onPlaceNote,
  });

  final Board board;
  final int color;
  final int size;

  /// Перша точка нової лінії.
  final void Function(DraftStroke stroke)? onStart;

  /// Наступні точки. Приходять частинами, щоб інші бачили лінію під час малювання.
  final void Function(List<Offset> points)? onPoints;
  final VoidCallback? onEnd;

  /// Якщо не null, натискання ставить нотатку замість лінії.
  final void Function(Offset point)? onPlaceNote;

  @override
  State<BoardCanvas> createState() => _BoardCanvasState();
}

class _BoardCanvasState extends State<BoardCanvas> {
  DraftStroke? _draft;

  /// Точки, які ще не надіслано.
  final _unsent = <Offset>[];
  Timer? _flushTimer;

  /// Палець, який малює. Інші пальці не заважають.
  int? _pointer;

  bool get _canDraw => widget.onStart != null;

  @override
  void dispose() {
    _flushTimer?.cancel();
    super.dispose();
  }

  void _begin(Offset point) {
    final draft = (color: widget.color, size: widget.size, points: [point]);
    _draft = draft;
    widget.onStart?.call(draft);
  }

  void _flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_unsent.isEmpty) return;
    widget.onPoints?.call(List.of(_unsent));
    _unsent.clear();
  }

  void _finish() {
    if (_draft == null) return;
    _flush();
    widget.onEnd?.call();
    setState(() {
      _draft = null;
      _pointer = null;
    });
  }

  void _down(PointerDownEvent event, double scale) {
    if (!_canDraw || _pointer != null) return;
    final point = _toBoard(event.localPosition, scale);
    if (widget.onPlaceNote case final place?) return place(point);
    _pointer = event.pointer;
    setState(() => _begin(point));
  }

  void _move(PointerMoveEvent event, double scale) {
    final draft = _draft;
    if (draft == null || event.pointer != _pointer) return;
    final point = _toBoard(event.localPosition, scale);
    final last = draft.points.last;
    // Майже та сама точка нічого не додає до малюнка.
    if ((point - last).distance < 3) return;
    if (draft.points.length >= maxPointsPerStroke) {
      // Дуже довгу лінію продовжуємо новою, бо сервер обмежує довжину.
      _flush();
      widget.onEnd?.call();
      _begin(last);
    }
    setState(() => _draft!.points.add(point));
    _unsent.add(point);
    if (_unsent.length >= maxPointsPerPart) _flush();
    // Частина йде щонайменше раз на 50 мс.
    _flushTimer ??= Timer(const Duration(milliseconds: 50), _flush);
  }

  void _up(PointerEvent event) {
    if (event.pointer == _pointer) _finish();
  }

  /// Переводить місце на екрані в цілі одиниці дошки.
  Offset _toBoard(Offset local, double scale) => Offset(
    (local.dx / scale).roundToDouble().clamp(0, boardWidth),
    (local.dy / scale).roundToDouble().clamp(0, boardHeight),
  );

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: boardWidth / boardHeight,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxWidth / boardWidth;
        return Semantics(
          label: 'Спільна дошка',
          child: Listener(
            onPointerDown: (event) => _down(event, scale),
            onPointerMove: (event) => _move(event, scale),
            onPointerUp: _up,
            onPointerCancel: _up,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CustomPaint(
                size: Size.infinite,
                painter: BoardPainter(widget.board, draft: _draft),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Малюнок 1600 × 900 у форматі PNG.
Future<Uint8List> renderBoardPng(Board board) async {
  final recorder = ui.PictureRecorder();
  BoardPainter(board)
      .paint(Canvas(recorder), const Size(boardWidth, boardHeight));
  final picture = recorder.endRecording();
  final image = await picture.toImage(boardWidth.toInt(), boardHeight.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
