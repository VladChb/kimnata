import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/screen_widget.dart';
import 'package:kimnata/screens/widget_view.dart';
import 'package:material_ui/material_ui.dart';

const clock = {
  'kind': 'clock',
  'color': '#FFC04D',
  'background': '#2B1D45',
  'size': 'small',
};

Map<String, Object>? readBack(Map<String, Object> widget) =>
    DeviceAction.tryParse({'type': 'show_widget', 'widget': widget})?.toJson();

void main() {
  test('віджети перетворюються туди й назад', () {
    for (final widget in <Map<String, Object>>[
      clock,
      {...clock, 'kind': 'timer', 'seconds': 90},
      {...clock, 'kind': 'photo', 'fileId': 'f1'}..remove('color'),
      {'kind': 'none'},
    ]) {
      expect(readBack(widget), {'type': 'show_widget', 'widget': widget});
    }
  });

  test('неправильні віджети відхиляються', () {
    for (final widget in <Map<String, Object>>[
      {...clock, 'kind': 'video'},
      {...clock, 'color': 'red'},
      {...clock, 'color': '#ffc04d'},
      {...clock, 'size': 'huge'},
      {...clock, 'extra': 1},
      {...clock, 'kind': 'timer', 'seconds': 0},
      {...clock, 'kind': 'timer', 'seconds': 86401},
      {...clock, 'kind': 'photo'}..remove('color'),
      {...clock}..remove('background'),
      {'kind': 'none', 'extra': 1},
    ]) {
      expect(readBack(widget), isNull, reason: '$widget');
    }
  });

  test('таймер рахує до нуля', () {
    expect(timerText(300, Duration.zero), '5:00');
    expect(timerText(300, const Duration(milliseconds: 1500)), '4:59');
    expect(timerText(3700, Duration.zero), '1:01:40');
    expect(timerText(5, const Duration(seconds: 5)), 'Час вийшов');
    expect(timerText(5, const Duration(hours: 1)), 'Час вийшов');
    expect(clockText(DateTime(2026, 12, 18, 9, 5)), '09:05');
  });

  testWidgets('прибране фото не ламає екран', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: WidgetView(
          widget: PhotoWidget(
            fileId: 'f1',
            background: 0,
            size: WidgetSize.large,
          ),
        ),
      ),
    );
    expect(find.text('Не вдалося відкрити фото'), findsOneWidget);
  });

  testWidgets('текст віджета не підкреслений', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: WidgetView(widget: ScreenWidget.defaultClock)),
    );
    // Так Flutter позначає текст, над яким немає Material.
    final text = tester.widget<RichText>(find.byType(RichText));
    expect(text.text.style!.decoration, isNot(TextDecoration.underline));
  });
}
