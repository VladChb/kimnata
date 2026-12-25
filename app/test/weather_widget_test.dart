import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/screen_widget.dart';
import 'package:kimnata/screens/calendar_view.dart';
import 'package:kimnata/screens/widget_form.dart';
import 'package:kimnata/screens/widget_view.dart';
import 'package:kimnata/weather.dart';
import 'package:material_ui/material_ui.dart';

const calendar = {
  'kind': 'calendar',
  'color': '#FFC04D',
  'background': '#2B1D45',
  'size': 'small',
};
final weather = {...calendar, 'kind': 'weather', 'city': 'Львів'};

Map<String, Object>? readBack(Map<String, Object> widget) =>
    DeviceAction.tryParse({'type': 'show_widget', 'widget': widget})?.toJson();

Weather report({int ageMs = 0}) => Weather(
  city: 'Львів',
  temperature: -3,
  min: -7,
  max: 0,
  code: 71,
  ageMs: ageMs,
);

void main() {
  test('нові віджети перетворюються туди й назад', () {
    for (final widget in [calendar, weather]) {
      expect(readBack(widget), {'type': 'show_widget', 'widget': widget});
    }
    for (final widget in <Map<String, Object>>[
      {...calendar, 'city': 'Львів'},
      {...weather, 'city': ''},
      {...weather, 'city': 'а' * 61},
      {...weather, 'city': 'Львів\n'},
      {...weather}..remove('city'),
    ]) {
      expect(readBack(widget), isNull, reason: '$widget');
    }
  });

  test('тижні місяця починаються з понеділка', () {
    // 1 грудня 2026 — вівторок, 31 — четвер.
    final december = monthWeeks(2026, 12);
    expect(december.first, [null, 1, 2, 3, 4, 5, 6]);
    expect(december.last, [28, 29, 30, 31, null, null, null]);
    // Лютий, що починається з понеділка, займає рівно чотири тижні.
    expect(monthWeeks(2027, 2), hasLength(4));
    expect(monthWeeks(2028, 2).expand((week) => week), contains(29));
  });

  test('вік даних і опис погоди', () {
    expect(ageText(const Duration(seconds: 30)), 'Оновлено щойно');
    expect(ageText(const Duration(minutes: 59)), 'Оновлено 59 хв тому');
    expect(ageText(const Duration(hours: 5)), 'Оновлено 5 год тому');
    expect(weatherLook(0).text, 'Ясно');
    expect(weatherLook(86).text, 'Сніг');
    expect(weatherLook(12345).text, 'Погода невідома');
    expect(Weather.tryParse({'city': 'Львів'}), isNull);
  });

  Future<void> show(
    WidgetTester tester,
    ScreenWidget widget, [
    LoadWeather? load,
  ]) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WidgetView(widget: widget, loadWeather: load),
      ),
    );
    await tester.pump();
  }

  testWidgets('календар показує сьогоднішній день', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(
      tester,
      const CalendarWidget(
        color: 0xFFFFFF,
        background: 0,
        size: WidgetSize.large,
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp('Сьогодні\\s+${DateTime.now().day}')),
      findsOneWidget,
    );
    expect(find.text('Нд'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('погода: після збою лишаються останні дані з їхнім віком', (
    tester,
  ) async {
    final cities = <String>[];
    WeatherReply reply = (weather: null, error: 'weather_unavailable');
    Future<WeatherReply> load(String city) async {
      cities.add(city);
      return reply;
    }

    const widget = WeatherWidget(
      city: 'Львів',
      color: 0xFFFFFF,
      background: 0,
      size: WidgetSize.large,
    );
    await show(tester, widget, load);
    expect(find.textContaining('погода недоступна'), findsOneWidget);

    // За хвилину пробуємо знову. Дані старі: на сервері немає інтернету.
    reply = (weather: report(ageMs: 7200000), error: null);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('-3°'), findsOneWidget);
    expect(find.text('Сніг, від -7° до 0°'), findsOneWidget);
    expect(
      find.text('Оновлено 2 год тому · дані Open-Meteo.com'),
      findsOneWidget,
    );

    reply = (weather: null, error: 'timeout');
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('-3°'), findsOneWidget);
    expect(cities, ['Львів', 'Львів', 'Львів']);
  });

  testWidgets('форма: місто обов\'язкове', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ScreenWidget? value = ScreenWidget.defaultClock;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WidgetForm(
              initial: ScreenWidget.defaultClock,
              items: const [],
              onChanged: (widget) => value = widget,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Годинник'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Погода').last);
    await tester.pumpAndSettle();
    expect(value, isNull);
    expect(find.text('Напишіть назву міста'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Львів ');
    await tester.pump();
    expect((value! as WeatherWidget).city, 'Львів');
    expect(find.textContaining('покаже сам пристрій'), findsOneWidget);
  });
}
