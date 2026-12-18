import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/pairing_code.dart';
import 'package:kimnata/qr_code.dart';
import 'package:kimnata/screens/add_device_screen.dart';
import 'package:kimnata/screens/scan_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'fakes.dart';

void main() {
  test('код розпізнається в будь-якому записі, а чужий текст ні', () {
    expect(parsePairingCode('K7MP4XRD'), 'K7MP4XRD');
    expect(parsePairingCode(' k7mp-4xrd '), 'K7MP4XRD');
    for (final text in [
      '',
      'K7MP',
      'K7MP4XRD2',
      // Нуль і літера O не використовуються.
      'K7MP4XR0',
      'K7MP4XRO',
      'https://example.com',
    ]) {
      expect(parsePairingCode(text), isNull, reason: text);
    }
  });

  testWidgets('QR-код має світле поле й кутовий квадрат', (tester) async {
    // 21 клітинка коду та по 4 клітинки поля з кожного боку, по 10 пікселів.
    const cell = 10;
    const size = (21 + 8) * cell;
    final key = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: QrCodeView('K7MP4XRD', size: size.toDouble()),
        ),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final pixels = await tester.runAsync(() async {
      final image = await boundary.toImage();
      return image.toByteData(format: ui.ImageByteFormat.rawRgba);
    });
    int red(int row, int column) =>
        pixels!.getUint8(((row * cell + 5) * size + column * cell + 5) * 4);
    expect(red(0, 0), 255);
    expect(red(3, 3), 255);
    expect(red(4, 4), 0);
    expect(red(5, 5), 255);
    expect(red(7, 7), 0);
  });

  group('сканування', () {
    late FakeServer server;
    setUp(() {
      server = FakeServer()
        ..reply = (_) =>
            FakeServer.json(200, {'name': 'Laptop', 'platform': 'windows'});
    });

    Future<void> openScanner(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AddDeviceScreen(
            api: server.api,
            session: (
              serverUrl: 'http://192.168.0.10:3000',
              token: 'secret-token',
              email: 'me@example.com',
            ),
            canScan: true,
          ),
        ),
      );
      await tester.tap(find.text('Сканувати QR-код'));
      await tester.pumpAndSettle();
      expect(find.byType(ScanScreen), findsOneWidget);
    }

    /// Імітує камеру, яка побачила QR-код.
    void detect(WidgetTester tester, String text) => tester
        .widget<MobileScanner>(find.byType(MobileScanner))
        .onDetect!(BarcodeCapture(barcodes: [Barcode(rawValue: text)]));

    testWidgets('після сканування пристрій ще треба підтвердити', (
      tester,
    ) async {
      await openScanner(tester);
      detect(tester, 'K7MP4XRD');
      // Повторне спрацювання камери не закриває зайвий екран.
      detect(tester, 'K7MP4XRD');
      await tester.pumpAndSettle();
      expect(find.byType(ScanScreen), findsNothing);
      expect(find.text('Laptop'), findsOneWidget);
      expect(find.text('Підтвердити'), findsOneWidget);
      expect(server.requests.single.url.path, '/pairing/lookup');
      expect(server.requests.single.body, contains('K7MP4XRD'));
    });

    testWidgets('чужий QR-код не надсилається на сервер', (tester) async {
      await openScanner(tester);
      detect(tester, 'https://example.com/K7MP4XRD');
      await tester.pumpAndSettle();
      expect(find.text('Це не код підключення «Кімнати»'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('без камери можна ввести код вручну', (tester) async {
      await openScanner(tester);
      final error =
          tester
              .widget<MobileScanner>(find.byType(MobileScanner))
              .errorBuilder!(
            tester.element(find.byType(MobileScanner)),
            const MobileScannerException(
              errorCode: MobileScannerErrorCode.permissionDenied,
            ),
          );
      await tester.tap(find.text('Ввести код вручну'));
      await tester.pumpAndSettle();
      expect(find.text('Код із ПК'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(home: error));
      expect(find.textContaining('Немає доступу до камери'), findsOneWidget);
    });
  });
}
