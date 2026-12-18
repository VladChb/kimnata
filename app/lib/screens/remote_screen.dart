import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../device_action.dart';
import '../error_text.dart';
import '../room_connection.dart';
import 'device_dialogs.dart';
import 'pc_card.dart';

/// Пульт: усі пристрої власника та кнопки команд.
class RemoteScreen extends StatefulWidget {
  const RemoteScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
  });

  final ApiClient api;
  final Session session;
  final RoomConnection connection;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen> {
  final _site = TextEditingController(text: 'https://example.com');
  String? _error;

  void _openSite(String deviceId) {
    final action = OpenUrlAction.tryCreate(_site.text.trim());
    setState(() {
      _error = action == null ? 'Адреса має починатися з https://' : null;
    });
    if (action != null) widget.connection.sendAction(deviceId, action);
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
    _site.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Пульт')),
      body: SafeArea(
        // Перемальовує вміст після кожного notifyListeners().
        child: ListenableBuilder(
          listenable: connection,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(connection.message, textAlign: TextAlign.center),
              if (error != null) Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              TextField(
                controller: _site,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Адреса сайту'),
              ),
              const SizedBox(height: 16),
              // Без зв'язку із сервером статус невідомий, тому список порожній.
              if (connection.isOnline && connection.pcs.isEmpty)
                const Text(
                  'Ще немає пристроїв. Поверніться й натисніть '
                  '«Додати пристрій»',
                  textAlign: TextAlign.center,
                ),
              for (final pc in connection.pcs)
                Padding(
                  // Ключ не дає повзунку перейти до іншого ПК,
                  // коли список змінився.
                  key: ValueKey(pc.deviceId),
                  padding: const EdgeInsets.only(bottom: 32),
                  child: PcCard(
                    pc: pc,
                    onAction: (action) =>
                        connection.sendAction(pc.deviceId, action),
                    onOpenSite: () => _openSite(pc.deviceId),
                    onRename: () => _rename(pc),
                    onRemove: () => _remove(pc),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
