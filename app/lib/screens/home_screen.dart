import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../device_action.dart';
import '../room_connection.dart';
import '../system_controller.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.session,
    required this.onLogout,
    this.systemController,
  });

  final Session session;
  final VoidCallback onLogout;

  /// null, якщо ця платформа не виконує команди ПК.
  final SystemController? systemController;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _site = TextEditingController(text: 'https://example.com');
  RoomConnection? _connection;
  String? _error;

  void _connect(DeviceRole role) {
    final connection = RoomConnection(
      serverUrl: widget.session.serverUrl,
      role: role,
      name: role == DeviceRole.pc ? "Мій комп'ютер" : 'Пульт',
      systemController: widget.systemController,
    )..connect();
    setState(() {
      _error = null;
      _connection = connection;
    });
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
                    if (connection.role == DeviceRole.controller)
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
    FilledButton(
      onPressed: () => _connect(DeviceRole.controller),
      child: const Text('Пульт'),
    ),
    if (widget.systemController != null) ...[
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => _connect(DeviceRole.pc),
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
    if (connection.pcs.isEmpty)
      const Text('Немає підключених ПК', textAlign: TextAlign.center),
    for (final pc in connection.pcs) ...[
      Text(pc.name, style: Theme.of(context).textTheme.titleLarge),
      FilledButton(
        onPressed: () => _openSite(connection, pc.deviceId),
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
                onPressed: () =>
                    connection.sendAction(pc.deviceId, SlidesAction(direction)),
                child: Text(label),
              ),
            ),
        ],
      ),
    ],
  ];
}
