import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../pairing_code.dart';

/// Читає QR-код камерою та повертає код підключення попередньому екрану.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _isDone = false;
  String _hint = 'Наведіть камеру на QR-код на екрані ПК';

  void _onDetect(BarcodeCapture capture) {
    // Камера може надіслати той самий код кілька разів поспіль.
    if (_isDone || capture.barcodes.isEmpty) return;
    for (final barcode in capture.barcodes) {
      final code = parsePairingCode(barcode.rawValue ?? '');
      if (code == null) continue;
      _isDone = true;
      return Navigator.of(context).pop(code);
    }
    setState(() => _hint = 'Це не код підключення «Кімнати»');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сканувати QR-код')),
      body: SafeArea(
        child: Column(
          // Розтягує вміст на всю ширину, навіть доки камера не ввімкнулася.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: MobileScanner(
                onDetect: _onDetect,
                errorBuilder: (context, error) => _buildError(error.errorCode),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_hint, textAlign: TextAlign.center),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Ввести код вручну'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(MobileScannerErrorCode code) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        code == MobileScannerErrorCode.permissionDenied
            ? 'Немає доступу до камери. Дозвольте його в налаштуваннях '
                  'телефона або введіть код вручну.'
            : 'Камера недоступна. Введіть код вручну.',
        textAlign: TextAlign.center,
      ),
    ),
  );
}
