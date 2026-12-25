import 'package:material_ui/material_ui.dart';

import '../hosted_room.dart';
import '../server_url.dart';
import 'room_invite.dart';
import 'wheel_view.dart';

/// Колесо вибору на екрані ведучого.
class WheelHostView extends StatelessWidget {
  const WheelHostView({
    super.key,
    required this.room,
    required this.serverUrl,
    required this.onSpin,
  });

  final HostedWheel room;
  final String serverUrl;
  final VoidCallback onSpin;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 24,
    children: [
      if (room.spin == null)
        RoomInvite(code: room.code, serverUrl: serverUrl)
      else
        Text('Код ${roomCodeText(room.code)}'),
      WheelView(
        items: room.items,
        spin: room.spin,
        size: 280,
        resultStyle: Theme.of(context).textTheme.headlineSmall,
        onSpin: onSpin,
      ),
      if (room.items.length < 2)
        const Text(
          'Колесо запрацює, коли зайдуть щонайменше двоє учасників.',
          textAlign: TextAlign.center,
        ),
    ],
  );
}
