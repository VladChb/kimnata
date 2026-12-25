import 'package:material_ui/material_ui.dart';

/// Питає нову назву. Повертає null, якщо людина передумала.
Future<String?> askName(BuildContext context, String currentName) =>
    showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(currentName),
    );

Future<bool> confirmDeviceRemoval(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Видалити «$name»?',
      text:
          'ПК одразу від\'єднається. Щоб керувати ним знову, '
          'його доведеться підключити за новим кодом.',
      button: 'Видалити',
    );

Future<bool> confirmSleep(BuildContext context, String name) => _confirm(
  context,
  title: 'Приспати «$name»?',
  text: 'Розбудити ПК можна буде лише вручну.',
  button: 'Приспати',
);

Future<bool> confirmShutdown(BuildContext context, String name) => _confirm(
  context,
  title: 'Вимкнути «$name»?',
  text: 'Збережіть роботу на ПК. Увімкнути його можна буде лише вручну.',
  button: 'Вимкнути',
);

Future<bool> confirmTemplateRun(BuildContext context, String name) => _confirm(
  context,
  title: 'Запустити «$name»?',
  text:
      'Шаблон присипляє або вимикає ПК. Збережіть роботу на них. '
      'Увімкнути ПК можна буде лише вручну.',
  button: 'Запустити',
);

Future<bool> confirmScheduledStop(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Дозволити «$name» за розкладом?',
      text:
          'Шаблон присиплятиме або вимикатиме ПК сам, без запитання. '
          'Незбережену роботу може бути втрачено.',
      button: 'Дозволити',
    );

Future<bool> confirmTemplateRemoval(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Видалити «$name»?',
      text: 'Шаблон і його журнал зникнуть назавжди. Пристрої лишаться.',
      button: 'Видалити',
    );

Future<bool> confirmQuizRemoval(BuildContext context, String name) => _confirm(
  context,
  title: 'Видалити «$name»?',
  text: 'Вікторина та всі її питання зникнуть назавжди.',
  button: 'Видалити',
);

Future<bool> confirmRoomClosing(
  BuildContext context, {
  bool isBoard = false,
}) => _confirm(
  context,
  title: 'Закрити кімнату?',
  text: isBoard
      ? 'Учасники вийдуть, а малюнок зникне. Збережіть PNG, якщо він потрібен.'
      : 'Учасники вийдуть. Незавершене питання не збережеться.',
  button: 'Закрити кімнату',
);

Future<bool> confirmDiscard(BuildContext context) => _confirm(
  context,
  title: 'Вийти без збереження?',
  text: 'Незбережені зміни буде втрачено.',
  button: 'Вийти',
);

/// Повертає true, лише якщо людина натиснула [button].
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String button,
}) async {
  final isConfirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Скасувати'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(button),
        ),
      ],
    ),
  );
  // Натискання повз вікно закриває його без відповіді.
  return isConfirmed ?? false;
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.currentName);

  final String currentName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.currentName);

  void _save() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Нова назва'),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 50,
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Скасувати'),
        ),
        TextButton(onPressed: _save, child: const Text('Зберегти')),
      ],
    );
  }
}
