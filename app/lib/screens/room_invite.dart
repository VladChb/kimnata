import 'package:material_ui/material_ui.dart';

import '../qr_code.dart';
import '../server_url.dart';

/// Як зайти до кімнати: QR-код, 6 цифр та адреса.
class RoomInvite extends StatelessWidget {
  const RoomInvite({super.key, required this.code, required this.serverUrl});

  final String code;
  final String serverUrl;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      QrCodeView(guestPageUrl(serverUrl, code)),
      const SizedBox(height: 16),
      Text(
        roomCodeText(code),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.displayMedium,
      ),
      Text(
        'Наведіть камеру на код або відкрийте\n${guestPageUrl(serverUrl)}',
        textAlign: TextAlign.center,
      ),
      if (isThisDeviceOnly(serverUrl)) ...[
        const SizedBox(height: 16),
        const Text(thisDeviceOnlyHint, textAlign: TextAlign.center),
      ],
    ],
  );
}
