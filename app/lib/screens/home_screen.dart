import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../device_action.dart';
import '../error_text.dart';
import '../last_seen_text.dart';
import '../room_connection.dart';
import 'add_device_screen.dart';
import 'device_dialogs.dart';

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

  void _connect() {
    final connection = RoomConnection.controller(
      serverUrl: widget.session.serverUrl,
      token: widget.session.token,
    )..connect();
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

  void _disconnect() {
    final connection = _connection;
    setState(() => _connection = null);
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
    final name = await askDeviceName(context, pc.name);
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Кімната'),
        actions: [
          TextButton(onPressed: widget.onLogout, child: const Text('Вийти')),
        ],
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
                    OutlinedButton(
                      onPressed: _disconnect,
                      child: const Text('Відключитися'),
                    ),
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
    );
  }

  List<Widget> _buildStart() => [
    Text(widget.session.email, textAlign: TextAlign.center),
    const SizedBox(height: 24),
    FilledButton(onPressed: _connect, child: const Text('Пульт')),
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
    for (final pc in connection.pcs) ...[
      Row(
        children: [
          Expanded(
            child: Text(pc.name, style: Theme.of(context).textTheme.titleLarge),
          ),
          IconButton(
            tooltip: 'Перейменувати',
            onPressed: () => _rename(pc),
            icon: const Icon(Icons.edit),
          ),
          IconButton(
            tooltip: 'Видалити',
            onPressed: () => _remove(pc),
            icon: const Icon(Icons.delete),
          ),
        ],
      ),
      Text(
        pc.isOnline ? 'онлайн' : lastSeenText(pc.lastSeenAt, DateTime.now()),
      ),
      FilledButton(
        // Кнопка без дії (null) стає сірою.
        onPressed: pc.isOnline
            ? () => _openSite(connection, pc.deviceId)
            : null,
        child: const Text('Відкрити сайт'),
      ),
      Row(
        spacing: 16,
        children: [
          for (final (label, direction) in [
            ('Назад', SlideDirection.previous),
            ('Вперед', SlideDirection.next),
          ])
            Expanded(
              child: FilledButton(
                onPressed: pc.isOnline
                    ? () => connection.sendAction(
                        pc.deviceId,
                        SlidesAction(direction),
                      )
                    : null,
                child: Text(label),
              ),
            ),
        ],
      ),
    ],
  ];
}
