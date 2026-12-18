import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../device_pairing.dart';
import '../error_text.dart';
import '../launch_items.dart';
import '../qr_code.dart';
import '../room_connection.dart';
import '../server_url.dart';
import '../system_controller.dart';
import 'launch_items_view.dart';

/// Підключає цей ПК за кодом, а потім виконує команди з пульта.
class ThisPcScreen extends StatefulWidget {
  const ThisPcScreen({
    super.key,
    required this.pairing,
    required this.systemController,
    required this.launchItems,
    required this.onClose,
    this.lastServerUrl,
  });

  final DevicePairing pairing;
  final SystemController systemController;
  final LaunchItems launchItems;
  final VoidCallback onClose;
  final String? lastServerUrl;

  @override
  State<ThisPcScreen> createState() => _ThisPcScreenState();
}

class _ThisPcScreenState extends State<ThisPcScreen> {
  late final _address = TextEditingController(
    text:
        widget.pairing.device?.serverUrl ??
        widget.lastServerUrl ??
        'http://192.168.0.229:3000',
  );
  late final _name = TextEditingController(
    text: widget.pairing.device?.name ?? Platform.localHostname,
  );
  RoomConnection? _connection;
  String? _problem;

  @override
  void initState() {
    super.initState();
    widget.pairing.addListener(_onPairingChanged);
    _syncConnection();
  }

  void _onPairingChanged() => setState(_syncConnection);

  /// Підключений ПК одразу чекає на команди.
  void _syncConnection() {
    final device = widget.pairing.device;
    if (device == null) {
      _connection?.dispose();
      _connection = null;
    } else {
      _connection ??= RoomConnection.pc(
        serverUrl: device.serverUrl,
        deviceKey: device.key,
        systemController: widget.systemController,
        launchItems: widget.launchItems,
        onNameChanged: widget.pairing.updateName,
      )..connect();
    }
  }

  Future<void> _start() async {
    final serverUrl = parseServerUrl(_address.text);
    final name = _name.text.trim();
    setState(() {
      _problem = switch (name.length) {
        _ when serverUrl == null => serverUrlHint,
        0 || > 50 => 'Назва має містити від 1 до 50 символів',
        _ => null,
      };
    });
    if (serverUrl == null || _problem != null) return;

    // Назви платформ у Dart і на сервері однакові: windows, linux.
    await widget.pairing.start(serverUrl, name, Platform.operatingSystem);
  }

  void _close() {
    widget.pairing.cancel();
    widget.onClose();
  }

  @override
  void dispose() {
    widget.pairing.removeListener(_onPairingChanged);
    _connection?.dispose();
    _address.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = _connection;
    final code = widget.pairing.code;
    final error = widget.pairing.error;
    final message =
        _problem ?? (error == null ? null : 'Помилка: ${errorText(error)}');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Цей ПК'),
        leading: BackButton(onPressed: _close),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (connection != null)
              ..._buildPaired(connection)
            else if (code != null)
              ..._buildCode(code)
            else
              ..._buildForm(),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(message, textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildForm() => [
    TextField(
      controller: _address,
      keyboardType: TextInputType.url,
      autocorrect: false,
      decoration: const InputDecoration(labelText: 'Адреса сервера'),
    ),
    const SizedBox(height: 16),
    TextField(
      controller: _name,
      decoration: const InputDecoration(labelText: 'Назва цього ПК'),
    ),
    const SizedBox(height: 24),
    FilledButton(
      onPressed: widget.pairing.isStarting ? null : _start,
      child: const Text('Отримати код'),
    ),
  ];

  List<Widget> _buildCode(String code) => [
    const Text(
      'На телефоні натисніть «Додати пристрій», '
      'скануйте QR-код або введіть код:',
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 24),
    Text(
      // Дві групи по 4 символи легше прочитати.
      '${code.substring(0, 4)}-${code.substring(4)}',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.displayMedium,
    ),
    const SizedBox(height: 24),
    // У QR-коді лише код. Таємний secret на екран не потрапляє.
    Center(child: QrCodeView(code)),
    const SizedBox(height: 24),
    const Text(
      'Код діє 5 хвилин. Чекаю на підтвердження…',
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 24),
    OutlinedButton(
      onPressed: widget.pairing.cancel,
      child: const Text('Скасувати'),
    ),
  ];

  List<Widget> _buildPaired(RoomConnection connection) => [
    Text(
      widget.pairing.device!.name,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleLarge,
    ),
    const SizedBox(height: 16),
    ListenableBuilder(
      listenable: connection,
      builder: (context, _) =>
          Text(connection.message, textAlign: TextAlign.center),
    ),
    const SizedBox(height: 24),
    LaunchItemsView(launchItems: widget.launchItems),
    const SizedBox(height: 48),
    OutlinedButton(
      onPressed: widget.pairing.forget,
      child: const Text('Підключити знову'),
    ),
  ];
}
