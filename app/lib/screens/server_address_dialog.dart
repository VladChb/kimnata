import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../error_text.dart';
import '../server_url.dart';

/// Змінює адресу сервера без виходу й повторного підключення.
/// [onChange] кидає ApiException, якщо за новою адресою сервера немає.
Future<void> showServerAddressDialog(
  BuildContext context, {
  required String current,
  required Future<void> Function(String serverUrl) onChange,
}) => showDialog<void>(
  context: context,
  builder: (_) => _ServerAddressDialog(current: current, onChange: onChange),
);

class _ServerAddressDialog extends StatefulWidget {
  const _ServerAddressDialog({required this.current, required this.onChange});

  final String current;
  final Future<void> Function(String serverUrl) onChange;

  @override
  State<_ServerAddressDialog> createState() => _ServerAddressDialogState();
}

class _ServerAddressDialogState extends State<_ServerAddressDialog> {
  late final _address = TextEditingController(text: widget.current);
  bool _isChecking = false;
  String? _error;

  Future<void> _save() async {
    final serverUrl = parseServerUrl(_address.text);
    if (serverUrl == null) return setState(() => _error = serverUrlHint);
    setState(() {
      _isChecking = true;
      _error = null;
    });
    try {
      await widget.onChange(serverUrl);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _error = 'Помилка: ${errorText(exception.code)}';
      });
    }
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AlertDialog(
      title: const Text('Адреса сервера'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          const Text(
            'Роутер може змінити адресу комп\'ютера. Нову показує вікно '
            'сервера після запуску.',
          ),
          TextField(
            controller: _address,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(hintText: serverUrlExample),
          ),
          if (error != null) Text(error),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Скасувати'),
        ),
        TextButton(
          onPressed: _isChecking ? null : _save,
          child: const Text('Зберегти'),
        ),
      ],
    );
  }
}
