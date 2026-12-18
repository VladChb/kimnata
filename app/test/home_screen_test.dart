import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/home_screen.dart';
import 'package:kimnata/system_controller.dart';
import 'package:material_ui/material_ui.dart';

class _FakeController implements SystemController {
  @override
  Future<void> openUrl(Uri url) async {}

  @override
  Future<void> turnSlide(SlideDirection direction) async {}
}

void main() {
  testWidgets('«Цей ПК» видно лише там, де можна виконувати команди', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: HomeScreen(systemController: null)),
    );
    expect(find.text('Пульт'), findsOneWidget);
    expect(find.text('Цей ПК'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(systemController: _FakeController())),
    );
    expect(find.text('Цей ПК'), findsOneWidget);
  });

  testWidgets('неправильна адреса сервера показує підказку', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: HomeScreen(systemController: null)),
    );
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('Пульт'));
    await tester.pump();
    expect(find.textContaining('Адреса має вигляд'), findsOneWidget);
  });
}
