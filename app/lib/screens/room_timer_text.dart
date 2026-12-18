import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../hosted_room.dart';

/// Відлік між станами, які надсилає сервер.
class RoomTimerText extends StatefulWidget {
  const RoomTimerText({super.key, required this.timer, this.style});

  final RoomTimer timer;
  final TextStyle? style;

  @override
  State<RoomTimerText> createState() => _RoomTimerTextState();
}

class _RoomTimerTextState extends State<RoomTimerText> {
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
    final seconds = '${widget.timer.secondsLeft} с';
    return Text(
      widget.timer.isPaused ? 'Пауза, $seconds' : seconds,
      style: widget.style,
    );
  }
}
