import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../board.dart';
import '../error_text.dart';
import '../file_saver.dart';
import '../hosted_room.dart';
import '../room_connection.dart';
import 'board_canvas.dart';
import 'room_invite.dart';

const _lilac = Color(0xFFCFC4E8);

/// Дошка на екрані ведучого. Ведучий малює разом з усіма,
/// а ще може очистити дошку та зберегти малюнок.
class BoardHostView extends StatefulWidget {
  const BoardHostView({
    super.key,
    required this.room,
    required this.connection,
    required this.onShowScreen,
    this.save = savePngFile,
  });

  final HostedBoard room;
  final RoomConnection connection;
  final VoidCallback onShowScreen;

  /// У тестах замінює вікно збереження файлу.
  final Future<bool> Function(String name, Uint8List bytes) save;

  @override
  State<BoardHostView> createState() => _BoardHostViewState();
}

class _BoardHostViewState extends State<BoardHostView> {
  int _color = 0;
  int _size = 1;

  /// Текст нотатки, яку поставить наступне натискання на дошку.
  String? _note;

  RoomConnection get _connection => widget.connection;

  void _show(String? error) {
    // Лінію вже скасували чи очистили: нічого пояснювати не треба.
    if (error == null || error == 'wrong_phase' || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Помилка: ${errorText(error)}')));
  }

  Future<void> _askNote() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _NoteDialog(),
    );
    if (text != null && mounted) setState(() => _note = text);
  }

  Future<void> _placeNote(Offset point) async {
    final text = _note;
    if (text == null) return;
    setState(() => _note = null);
    _show(await _connection.addNote(_color, point, text));
  }

  Future<void> _clear() async {
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистити дошку?'),
        content: const Text('Малюнок зникне в усіх учасників.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Скасувати'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Очистити'),
          ),
        ],
      ),
    );
    if (isConfirmed ?? false) _show(await _connection.clearBoard());
  }

  Future<void> _savePng() async {
    final bytes = await renderBoardPng(_connection.board);
    final now = DateTime.now();
    final stamp = [
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    ].map((part) => '$part'.padLeft(2, '0')).join('-');
    final isSaved = await widget.save('doshka-$stamp.png', bytes);
    if (isSaved && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Малюнок збережено')));
    }
  }

  void _invite() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      content: Column(
        children: [
          RoomInvite(code: widget.room.code, serverUrl: _connection.serverUrl),
          const SizedBox(height: 16),
          for (final person in widget.room.participants)
            Text(
              person.isOnline ? person.name : "${person.name} (немає зв'язку)",
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Закрити'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final onlineCount = room.participants.where((p) => p.isOnline).length;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        spacing: 8,
        children: [
          if (!_connection.isOnline)
            Text(_connection.message, textAlign: TextAlign.center),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              for (final (index, color) in boardColors.indexed)
                _ToolButton(
                  label: boardColorNames[index],
                  isSelected: _color == index,
                  onPressed: () => setState(() => _color = index),
                  // Обвідка, щоб темний колір було видно на темному тлі.
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: _lilac, width: 2),
                    ),
                  ),
                ),
              for (final (index, name) in boardSizeNames.indexed)
                _ToolButton(
                  label: name,
                  isSelected: _size == index,
                  onPressed: () => setState(() => _size = index),
                  child: CircleAvatar(
                    radius: 4.0 + index * 4,
                    backgroundColor: _lilac,
                  ),
                ),
              _ToolButton(
                label: 'Нотатка',
                isSelected: _note != null,
                onPressed: _note == null
                    ? _askNote
                    : () => setState(() => _note = null),
                child: const Icon(Icons.sticky_note_2_outlined),
              ),
              _ToolButton(
                label: 'Скасувати мою останню дію',
                isSelected: false,
                onPressed: () async => _show(await _connection.undoBoard()),
                child: const Icon(Icons.undo),
              ),
            ],
          ),
          if (_note != null)
            const Text(
              'Натисніть на дошку, щоб поставити нотатку',
              textAlign: TextAlign.center,
            ),
          Expanded(
            child: Center(
              child: BoardCanvas(
                board: _connection.board,
                color: _color,
                size: _size,
                onStart: (stroke) async => _show(
                  await _connection.startStroke(
                    stroke.color,
                    stroke.size,
                    stroke.points.first,
                  ),
                ),
                onPoints: (points) async =>
                    _show(await _connection.addStrokePoints(points)),
                onEnd: _connection.endStroke,
                onPlaceNote: _note == null ? null : _placeNote,
              ),
            ),
          ),
          Text(
            'Учасники: ${room.participants.length}, на зв\'язку: $onlineCount',
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _invite,
                child: const Text('Запросити'),
              ),
              OutlinedButton(
                onPressed: widget.onShowScreen,
                child: const Text('Показати на екрані'),
              ),
              OutlinedButton(onPressed: _clear, child: const Text('Очистити')),
              OutlinedButton(
                onPressed: _savePng,
                child: const Text('Зберегти PNG'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.label,
    required this.isSelected,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    isSelected: isSelected,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      side: isSelected ? const BorderSide(color: Colors.white, width: 2) : null,
    ),
    icon: child,
  );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog();

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();

  void _save() {
    final text = _text.text.trim();
    if (text.isNotEmpty) Navigator.of(context).pop(text);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Нотатка'),
    content: TextField(
      controller: _text,
      autofocus: true,
      maxLength: maxNoteLength,
      decoration: const InputDecoration(hintText: 'Текст нотатки'),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Скасувати'),
      ),
      TextButton(onPressed: _save, child: const Text('Далі')),
    ],
  );
}
