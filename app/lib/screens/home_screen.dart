import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../device_action.dart';
import '../error_text.dart';
import '../room_connection.dart';
import 'add_device_screen.dart';
import 'device_dialogs.dart';
import 'pc_card.dart';
import 'templates_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.session,
    required this.onLogout,
    this.onOpenThisPc,
  });

  final ApiClient api;
  final Session session;
  final VoidCallback onLogout;

  /// null, якщо ця платформа не виконує команди ПК.
  final VoidCallback? onOpenThisPc;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _site = TextEditingController(text: 'https://example.com');
  RoomConnection? _connection;
  String? _error;

  RoomConnection _createConnection() => RoomConnection.controller(
    serverUrl: widget.session.serverUrl,
    token: widget.session.token,
  )..connect();

  void _connect() {
    final connection = _createConnection();
    setState(() {
      _error = null;
      _connection = connection;
    });
  }

  void _addDevice() {
    // Відкриває екран поверх цього, стрілка «назад» з'являється сама.
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddDeviceScreen(
          api: widget.api,
          session: widget.session,
          canScan: Platform.isAndroid,
        ),
      ),
    );
  }

  Future<void> _openTemplates() async {
    // З'єднання потрібне, щоб показати ПК та їхні програми.
    final connection = _createConnection();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplatesScreen(
          api: widget.api,
          session: widget.session,
          connection: connection,
        ),
      ),
    );
    connection.dispose();
  }

  void _disconnect() {
    final connection = _connection;
    setState(() {
      _error = null;
      _connection = null;
    });
    connection?.dispose();
  }

  void _openSite(RoomConnection connection, String deviceId) {
    final action = OpenUrlAction.tryCreate(_site.text.trim());
    setState(() {
      _error = action == null ? 'Адреса має починатися з https://' : null;
    });
    if (action != null) connection.sendAction(deviceId, action);
  }

  Future<void> _rename(RemotePc pc) async {
    final name = await askName(context, pc.name);
    if (name == null || name == pc.name) return;
    final Session(:serverUrl, :token) = widget.session;
    await _change(widget.api.renameDevice(serverUrl, token, pc.deviceId, name));
  }

  Future<void> _remove(RemotePc pc) async {
    if (!await confirmDeviceRemoval(context, pc.name)) return;
    final Session(:serverUrl, :token) = widget.session;
    await _change(widget.api.removeDevice(serverUrl, token, pc.deviceId));
  }

  /// Новий список надішле сервер, тому тут показуємо лише помилку.
  Future<void> _change(Future<void> request) async {
    String? error;
    try {
      await request;
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (mounted) setState(() => _error = error);
  }

  @override
  void dispose() {
    _connection?.dispose();
    _site.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = _connection;
    return PopScope(
      // Пульт — не окремий екран, тому кнопку «назад» обробляємо самі:
      // вона повертає в меню, а не закриває застосунок.
      canPop: connection == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _disconnect();
      },
      child: Scaffold(
        appBar: connection == null
            ? AppBar(
                title: const Text('Кімната'),
                actions: [
                  TextButton(
                    onPressed: widget.onLogout,
                    child: const Text('Вийти'),
                  ),
                ],
              )
            : AppBar(
                leading: BackButton(onPressed: _disconnect),
                title: const Text('Пульт'),
              ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              if (connection == null)
                ..._buildStart()
              else
                // Перемальовує вміст після кожного notifyListeners().
                ListenableBuilder(
                  listenable: connection,
                  builder: (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Text(connection.message, textAlign: TextAlign.center),
                      ..._buildRemote(connection),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStart() => [
    Text(widget.session.email, textAlign: TextAlign.center),
    const SizedBox(height: 24),
    FilledButton(onPressed: _connect, child: const Text('Пульт')),
    const SizedBox(height: 16),
    OutlinedButton(onPressed: _openTemplates, child: const Text('Шаблони')),
    const SizedBox(height: 16),
    OutlinedButton(onPressed: _addDevice, child: const Text('Додати пристрій')),
    if (widget.onOpenThisPc != null) ...[
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: widget.onOpenThisPc,
        child: const Text('Цей ПК'),
      ),
    ],
  ];

  List<Widget> _buildRemote(RoomConnection connection) => [
    TextField(
      controller: _site,
      keyboardType: TextInputType.url,
      decoration: const InputDecoration(labelText: 'Адреса сайту'),
    ),
    // Без зв'язку із сервером статус невідомий, тому список порожній.
    if (connection.isOnline && connection.pcs.isEmpty)
      const Text(
        'Ще немає пристроїв. Поверніться й натисніть «Додати пристрій»',
        textAlign: TextAlign.center,
      ),
    for (final pc in connection.pcs)
      PcCard(
        // Ключ не дає повзунку перейти до іншого ПК, коли список змінився.
        key: ValueKey(pc.deviceId),
        pc: pc,
        onAction: (action) => connection.sendAction(pc.deviceId, action),
        onOpenSite: () => _openSite(connection, pc.deviceId),
        onRename: () => _rename(pc),
        onRemove: () => _remove(pc),
      ),
  ];
}
