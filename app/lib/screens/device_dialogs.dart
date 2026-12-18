import 'package:material_ui/material_ui.dart';

/// Питає нову назву. Повертає null, якщо людина передумала.
Future<String?> askDeviceName(BuildContext context, String currentName) =>
    showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(currentName),
    );

/// Повертає true, лише якщо людина підтвердила видалення.
Future<bool> confirmDeviceRemoval(BuildContext context, String name) async {
  final isConfirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Видалити «$name»?'),
      content: const Text(
        'ПК одразу від\'єднається. Щоб керувати ним знову, '
        'його доведеться підключити за новим кодом.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Скасувати'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Видалити'),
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
