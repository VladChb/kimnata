import 'package:material_ui/material_ui.dart';

/// Питає нову назву. Повертає null, якщо людина передумала.
Future<String?> askDeviceName(BuildContext context, String currentName) =>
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
