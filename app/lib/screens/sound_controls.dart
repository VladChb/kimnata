import 'package:material_ui/material_ui.dart';

import '../device_action.dart';
import '../system_controller.dart';

/// Повзунок гучності та кнопка вимкнення звуку.
class SoundControls extends StatefulWidget {
  const SoundControls({super.key, required this.sound, required this.onAction});

  /// null, якщо ПК офлайн або не повідомив свою гучність.
  final Sound? sound;
  final ValueChanged<DeviceAction> onAction;

  @override
  State<SoundControls> createState() => _SoundControlsState();
}

class _SoundControlsState extends State<SoundControls> {
  /// Місце, куди людина пересунула повзунок. null: показуємо гучність ПК.
  double? _moved;
  bool _isMoving = false;

  @override
  void didUpdateWidget(SoundControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Надійшли новини від сервера. Якщо команда не вдалася,
    // повзунок повернеться на справжню гучність.
    if (!_isMoving) _moved = null;
  }

  @override
  Widget build(BuildContext context) {
    final sound = widget.sound;
    final level = _moved ?? sound?.level.toDouble() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          sound == null ? 'Гучність невідома' : 'Гучність: ${level.round()}',
        ),
        Slider(
          value: level,
          max: 100,
          // Без дії (null) повзунок стає сірим.
          onChanged: sound == null
              ? null
              : (value) => setState(() {
                  _isMoving = true;
                  _moved = value;
                }),
          // Надсилаємо одну команду, коли палець відпустили.
          onChangeEnd: (value) {
            _isMoving = false;
            widget.onAction(VolumeAction(value.round()));
          },
        ),
        OutlinedButton(
          onPressed: sound == null
              ? null
              : () => widget.onAction(MuteAction(!sound.isMuted)),
          child: Text(
            sound?.isMuted ?? false ? 'Увімкнути звук' : 'Вимкнути звук',
          ),
        ),
      ],
    );
  }
}
