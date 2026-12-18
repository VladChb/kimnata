import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/launch_items.dart';
import 'package:kimnata/screens/launch_items_view.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  late FakeSecretStore store;
  late LaunchItems list;
  setUp(() {
    store = FakeSecretStore();
    list = LaunchItems(store);
  });

  test('список зберігається після перезапуску', () async {
    await list.add(LaunchKind.app, r'C:\Program Files\Notes.App\notes.exe');
    await list.add(LaunchKind.file, '/home/me/Захист 1.2.odp');
    await list.rename(list.items.first.id, '  Нотатки ');
    expect(list.items.map((item) => item.name), ['Нотатки', 'Захист 1.2']);

    final restarted = LaunchItems(store);
    await restarted.load();
    expect(restarted.items, list.items);
  });

  test('скрипти й програми не можна додати як файл', () async {
    for (final (kind, name) in [
      (LaunchKind.file, 'a.bat'),
      (LaunchKind.file, 'a.PS1'),
      (LaunchKind.file, 'a.sh'),
      (LaunchKind.file, 'a.exe'),
      (LaunchKind.file, 'a.pptx.lnk'),
      (LaunchKind.app, 'a.bat'),
      (LaunchKind.app, 'a.txt'),
      (LaunchKind.app, 'exe'),
    ]) {
      expect(
        await list.add(kind, 'C:\\$name'),
        'file_type_forbidden',
        reason: '$kind $name',
      );
    }
    expect(list.items, isEmpty);
  });

  test('назва й кількість записів обмежені', () async {
    await list.add(LaunchKind.file, '${'x' * 80}.pdf');
    expect(list.items.single.name, hasLength(50));
    for (var i = 1; i < LaunchItems.maxItems; i++) {
      expect(await list.add(LaunchKind.file, '$i.pdf'), isNull);
    }
    expect(await list.add(LaunchKind.file, 'last.pdf'), 'too_many_items');
  });

  test('якщо зберегти не вдалося, список не змінюється', () async {
    store.fail = true;
    expect(await list.add(LaunchKind.file, 'a.pdf'), 'storage_failed');
    expect(list.items, isEmpty);
  });

  testWidgets('файл можна додати, перейменувати й прибрати', (tester) async {
    String? picked = r'C:\Docs\Захист.pptx';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LaunchItemsView(launchItems: list, pick: (_) async => picked),
        ),
      ),
    );
    await tester.tap(find.text('Додати файл'));
    await tester.pumpAndSettle();
    expect(find.text('Захист'), findsOneWidget);

    await tester.tap(find.byTooltip('Перейменувати'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Диплом');
    await tester.tap(find.text('Зберегти'));
    await tester.pumpAndSettle();
    expect(find.text('Диплом'), findsOneWidget);

    picked = r'C:\run.bat';
    await tester.tap(find.text('Додати файл'));
    await tester.pumpAndSettle();
    expect(find.textContaining('додати не можна'), findsOneWidget);

    // Людина закрила вікно вибору.
    picked = null;
    await tester.tap(find.text('Додати програму'));
    await tester.pumpAndSettle();
    expect(list.items, hasLength(1));

    await tester.tap(find.byTooltip('Прибрати зі списку'));
    await tester.pumpAndSettle();
    expect(list.items, isEmpty);
  });
}
