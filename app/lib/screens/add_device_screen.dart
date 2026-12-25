import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../pairing_code.dart';
import 'scan_screen.dart';

/// Власник вводить код із нового пристрою та підтверджує підключення.
class AddDeviceScreen extends StatefulWidget {
  const AddDeviceScreen({
    super.key,
    required this.api,
    required this.session,
    required this.canScan,
  });

  final ApiClient api;
  final Session session;

  /// Сканер працює лише на телефоні.
  final bool canScan;

  @override
  State<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

class _AddDeviceScreenState extends State<AddDeviceScreen> {
  final _input = TextEditingController();

  /// Код, для якого сервер повернув _found. Саме його й підтверджуємо.
  String _code = '';
  FoundDevice? _found;
  bool _isBusy = false;
  String? _message;

  late final _url = widget.session.serverUrl;
  late final _token = widget.session.token;

  Future<void> _find() async {
    final code = parsePairingCode(_input.text);
    if (code == null) {
      return setState(
        () => _message =
            'Код має 8 символів. У ньому не буває 0, 1 та літер O, I, L',
      );
    }
    await _run(() async {
      final found = await widget.api.lookupDevice(_url, _token, code);
      return () {
        _code = code;
        _found = found;
      };
    });
  }

  Future<void> _scan() async {
    final code = await Navigator.of(context)
        .push(MaterialPageRoute<String>(builder: (_) => const ScanScreen()));
    if (code == null || !mounted) return;
    _input.text = code;
    // Лише показує пристрій. Підтвердити його має власник.
    await _find();
  }

  Future<void> _confirm() => _run(() async {
    final added = await widget.api.confirmDevice(_url, _token, _code);
    return () {
      _found = null;
      _input.clear();
      _message = 'Пристрій «${added.name}» додано';
    };
  });

  /// Виконує запит, а потім показує його результат або помилку.
  Future<void> _run(Future<VoidCallback> Function() request) async {
    setState(() {
      _isBusy = true;
      _message = null;
    });
    VoidCallback apply;
    try {
      apply = await request();
    } on ApiException catch (error) {
      apply = () {
        _found = null;
        _message = 'Помилка: ${errorText(error.code)}';
      };
    }
    // Поки чекали, екран могли закрити.
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      apply();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Scaffold(
      appBar: AppBar(title: const Text('Додати пристрій')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (found == null) ..._buildInput() else ..._buildFound(found),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_message!, textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildInput() => [
    const Text('На ПК відкрийте «Цей ПК» і натисніть «Отримати код».'),
    const SizedBox(height: 16),
    TextField(
      controller: _input,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(labelText: 'Код із ПК'),
    ),
    const SizedBox(height: 24),
    FilledButton(onPressed: _isBusy ? null : _find, child: const Text('Далі')),
    if (widget.canScan) ...[
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: _isBusy ? null : _scan,
        child: const Text('Сканувати QR-код'),
      ),
    ],
  ];

  List<Widget> _buildFound(FoundDevice found) => [
    const Text('Додати цей пристрій?', textAlign: TextAlign.center),
    const SizedBox(height: 16),
    Text(
      found.name,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleLarge,
    ),
    Text(switch (found.platform) {
      'windows' => 'Windows',
      'linux' => 'Linux',
      'android' => 'Android',
      'web' => 'Браузер',
      final other => other,
    }, textAlign: TextAlign.center),
    const SizedBox(height: 24),
    FilledButton(
      onPressed: _isBusy ? null : _confirm,
      child: const Text('Підтвердити'),
    ),
    const SizedBox(height: 16),
    OutlinedButton(
      onPressed: _isBusy ? null : () => setState(() => _found = null),
      child: const Text('Скасувати'),
    ),
  ];
}
