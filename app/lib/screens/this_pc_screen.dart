import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../android_system_controller.dart';
import '../device_pairing.dart';
import '../error_text.dart';
import '../launch_items.dart';
import '../platform.dart';
import '../qr_code.dart';
import '../room_connection.dart';
import '../server_url.dart';
import '../system_controller.dart';
import 'big_screen_view.dart';
import 'launch_items_view.dart';
import 'server_address_dialog.dart';
import 'widget_view.dart';

/// Телефон і планшет також можуть бути пристроєм: вони показують віджети.
String get thisDeviceLabel =>
    isScreenDevice ? 'Цей пристрій як екран' : 'Цей ПК';

/// Підключає цей ПК за кодом, а потім виконує команди з пульта.
class ThisPcScreen extends StatefulWidget {
  const ThisPcScreen({
    super.key,
    required this.pairing,
    required this.systemController,
    required this.launchItems,
    required this.onClose,
    required this.onChangeServer,
    this.lastServerUrl,
  });

  final DevicePairing pairing;
  final SystemController systemController;
  final LaunchItems launchItems;
  final VoidCallback onClose;
  final Future<void> Function(String serverUrl) onChangeServer;
  final String? lastServerUrl;

  @override
  State<ThisPcScreen> createState() => _ThisPcScreenState();
}

class _ThisPcScreenState extends State<ThisPcScreen> {
  late final _address = TextEditingController(
    text:
        widget.pairing.device?.serverUrl ??
        pageServerUrl ??
        widget.lastServerUrl,
  );
  late final _name = TextEditingController(
    text: widget.pairing.device?.name ?? defaultDeviceName,
  );
  RoomConnection? _connection;
  String? _problem;

  @override
  void initState() {
    super.initState();
    widget.pairing.addListener(_onPairingChanged);
    _syncConnection();
    if (isAndroid) AndroidSystemController.keepOn(true);
  }

  void _onPairingChanged() => setState(_syncConnection);

  /// Підключений ПК одразу чекає на команди.
  void _syncConnection() {
    final device = widget.pairing.device;
    // Адресу змінили, тому старе з'єднання вже не потрібне.
    if (_connection != null && _connection?.serverUrl != device?.serverUrl) {
      _connection?.dispose();
      _connection = null;
    }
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
      _address.text = device.serverUrl;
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

    await widget.pairing.start(serverUrl, name, platformName);
  }

  void _close() {
    widget.pairing.cancel();
    widget.onClose();
  }

  @override
  void dispose() {
    if (isAndroid) AndroidSystemController.keepOn(false);
    widget.pairing.removeListener(_onPairingChanged);
    _connection?.dispose();
    _address.dispose();
    _name.dispose();
    super.dispose();
  }

  /// Кнопка «назад» спершу ховає віджет, а потім закриває екран.
  void _back() {
    final connection = _connection;
    if (connection == null || !connection.isScreenBusy) return _close();
    connection.hideWidget();
  }

  @override
  Widget build(BuildContext context) {
    final connection = _connection;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: connection == null
          ? _buildPage(context)
          : ListenableBuilder(
              listenable: connection,
              builder: (context, _) => connection.isScreenBusy
                  ? _buildWidget(connection)
                  : _buildPage(context),
            ),
    );
  }

  /// Віджет або кімната на весь екран. Закрити його можна натисканням або клавішею Esc.
  Widget _buildWidget(RoomConnection connection) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): connection.hideWidget,
    },
    child: Focus(
      autofocus: true,
      child: GestureDetector(
        onTap: connection.hideWidget,
        child: switch ((connection.shownWidget, connection.screenRoom)) {
          (final shown?, _) => WidgetView(
            widget: shown,
            photoPath: connection.shownPhotoPath,
            loadWeather: connection.loadWeather,
          ),
          (_, final room?) => BigScreenView(
            room: room,
            serverUrl: connection.serverUrl,
            board: connection.board,
          ),
          _ => const SizedBox(),
        },
      ),
    ),
  );

  Widget _buildPage(BuildContext context) {
    final connection = _connection;
    final code = widget.pairing.code;
    final error = widget.pairing.error;
    final message =
        _problem ?? (error == null ? null : 'Помилка: ${errorText(error)}');
    return Scaffold(
      appBar: AppBar(
        title: Text(thisDeviceLabel),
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
      decoration: const InputDecoration(
        labelText: 'Адреса сервера',
        hintText: serverUrlExample,
      ),
    ),
    const SizedBox(height: 16),
    TextField(
      controller: _name,
      decoration: InputDecoration(
        labelText: isScreenDevice ? 'Назва цього пристрою' : 'Назва цього ПК',
      ),
    ),
    const SizedBox(height: 24),
    FilledButton(
      onPressed: widget.pairing.isStarting ? null : _start,
      child: const Text('Отримати код'),
    ),
  ];

  List<Widget> _buildCode(String code) => [
    const Text(
      'На телефоні власника натисніть «Додати пристрій», '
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
    Text(connection.message, textAlign: TextAlign.center),
    if (!connection.isOnline) ...[
      const SizedBox(height: 8),
      Text(connection.serverUrl, textAlign: TextAlign.center),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: () => showServerAddressDialog(
          context,
          current: connection.serverUrl,
          onChange: widget.onChangeServer,
        ),
        child: const Text('Змінити адресу сервера'),
      ),
    ],
    const SizedBox(height: 24),
    if (isScreenDevice)
      const Padding(
        padding: EdgeInsets.only(bottom: 24),
        child: Text(
          'Лишіть цей екран відкритим: віджет з\'явиться тут. '
          'Натисніть на віджет, щоб закрити його.',
          textAlign: TextAlign.center,
        ),
      ),
    // Браузер не має доступу до файлів, тому списку там немає.
    if (!isWeb)
      LaunchItemsView(
        launchItems: widget.launchItems,
        photosOnly: isAndroid,
        pick: isAndroid ? pickPhotoPath : pickLaunchPath,
      ),
    const SizedBox(height: 48),
    OutlinedButton(
      onPressed: widget.pairing.forget,
      child: const Text('Підключити знову'),
    ),
  ];
}
