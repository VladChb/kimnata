import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../platform.dart';
import '../server_url.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.account, this.onOpenThisPc});

  final Account account;

  /// null, якщо ця платформа не виконує команди ПК.
  final VoidCallback? onOpenThisPc;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final _address = TextEditingController(
    // У браузері сервер — це сама сторінка, тому адресу підставляємо.
    text: pageServerUrl ?? widget.account.lastServerUrl,
  );
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isBusy = false;
  String? _error;

  /// Повертає підказку, якщо дані неправильні, або null.
  String? _findProblem(String? serverUrl, String email, String password) {
    if (serverUrl == null) return serverUrlHint;
    if (!email.contains('@')) return 'Введіть пошту';
    if (password.length < 8) {
      return 'Пароль має містити щонайменше 8 символів';
    }
    return null;
  }

  Future<void> _submit({required bool isNew}) async {
    final serverUrl = parseServerUrl(_address.text);
    final email = _email.text.trim();
    final password = _password.text;

    final problem = _findProblem(serverUrl, email, password);
    if (problem != null) return setState(() => _error = problem);

    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      final account = widget.account;
      await (isNew
          ? account.register(serverUrl!, email, password)
          : account.login(serverUrl!, email, password));
    } on ApiException catch (error) {
      // Після входу цього екрана вже немає, тому перевіряємо mounted.
      if (mounted) {
        setState(() => _error = 'Помилка: ${errorText(error.code)}');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Вхід')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Адреса сервера',
                hintText: serverUrlExample,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Пошта'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Пароль'),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _isBusy ? null : () => _submit(isNew: false),
              child: const Text('Увійти'),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _isBusy ? null : () => _submit(isNew: true),
              child: const Text('Створити обліковий запис'),
            ),
            if (widget.onOpenThisPc != null) ...[
              const SizedBox(height: 16),
              TextButton(
                onPressed: _isBusy ? null : widget.onOpenThisPc,
                child: Text(
                  isScreenDevice
                      ? 'Зробити екраном без входу'
                      : 'Підключити цей ПК без входу',
                ),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    );
  }
}
