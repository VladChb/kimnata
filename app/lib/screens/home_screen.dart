import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../platform.dart';
import '../room_connection.dart';
import '../template.dart';
import 'activities_screen.dart';
import 'add_device_screen.dart';
import 'host_screen.dart';
import 'quizzes_screen.dart';
import 'remote_screen.dart';
import 'room_view.dart';
import 'server_address_dialog.dart';
import 'template_run_screen.dart';
import 'templates_screen.dart';
import 'this_pc_screen.dart';

RoomConnection connectRemote(Session session) => RoomConnection.controller(
  serverUrl: session.serverUrl,
  token: session.token,
)..connect();

/// Головний екран: намальована кімната, шаблони та вхід до решти екранів.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.session,
    required this.onLogout,
    required this.onChangeServer,
    this.onOpenThisPc,
    this.connect = connectRemote,
  });

  final ApiClient api;
  final Session session;
  final VoidCallback onLogout;
  final Future<void> Function(String serverUrl) onChangeServer;

  /// null, якщо ця платформа не може бути пристроєм.
  final VoidCallback? onOpenThisPc;

  /// У тестах замінює справжнє з'єднання.
  final RoomConnection Function(Session session) connect;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Одне з'єднання для головного екрана, пульта й шаблонів.
  late final RoomConnection _connection = widget.connect(widget.session);
  List<Template> _templates = [];
  String? _selectedId;
  String? _error;
  bool _wasOnline = false;

  @override
  void initState() {
    super.initState();
    _wasOnline = _connection.isOnline;
    _connection.addListener(_onConnectionChanged);
    _loadTemplates();
  }

  void _onConnectionChanged() {
    // Зв'язок повернувся: шаблони могли змінити на іншому пристрої.
    if (_connection.isOnline && !_wasOnline) _loadTemplates();
    _wasOnline = _connection.isOnline;
  }

  Future<void> _loadTemplates() async {
    final Session(:serverUrl, :token) = widget.session;
    String? error;
    var templates = _templates;
    try {
      templates = await widget.api.listTemplates(serverUrl, token);
    } on ApiException catch (exception) {
      error = 'Шаблони: ${errorText(exception.code)}';
      if (exception.code == 'server_unavailable' && templates.isEmpty) {
        templates = widget.api.cachedTemplates() ?? [];
        if (templates.isNotEmpty) error = '$error\n$savedCopyNote';
      }
    }
    if (!mounted) return;
    setState(() {
      _templates = templates;
      _error = error;
    });
  }

  /// Відкриває екран поверх цього, а після повернення оновлює шаблони.
  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _loadTemplates();
  }

  @override
  void dispose() {
    _connection
      ..removeListener(_onConnectionChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Кімната'),
        actions: [
          TextButton(onPressed: widget.onLogout, child: const Text('Вийти')),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              // На широкому вікні ПК малюнок не має займати все місце.
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListenableBuilder(
                listenable: _connection,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [..._buildRoom(), ..._buildMenu()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildRoom() {
    final online = _connection.pcs.where((pc) => pc.isOnline);
    final selected = _templates.where((t) => t.id == _selectedId).firstOrNull;
    // Шаблон, який виконується зараз, важливіший за вибраний.
    final running = _templates
        .where((t) => _connection.runs[t.id]?.isRunning ?? false)
        .firstOrNull;
    final error = _error;
    return [
      RoomView(
        scene: (running ?? selected)?.scene ?? RoomScene.day,
        hasPc: online.any((pc) => !pc.isScreenOnly),
        hasScreen: online.any((pc) => pc.isScreenOnly),
      ),
      Text(
        !_connection.isOnline
            ? _connection.message
            : _connection.pcs.isEmpty
            ? 'Ще немає пристроїв. Натисніть «Додати пристрій».'
            : 'Пристрої онлайн: ${online.length} з ${_connection.pcs.length}',
        textAlign: TextAlign.center,
      ),
      if (!_connection.isOnline) ...[
        Text(_connection.serverUrl, textAlign: TextAlign.center),
        OutlinedButton(
          onPressed: () => showServerAddressDialog(
            context,
            current: _connection.serverUrl,
            onChange: widget.onChangeServer,
          ),
          child: const Text('Змінити адресу сервера'),
        ),
      ],
      if (_templates.isNotEmpty) _buildTemplates(),
      if (selected != null)
        FilledButton.icon(
          onPressed: () => _open(
            TemplateRunScreen(
              api: widget.api,
              session: widget.session,
              connection: _connection,
              template: selected,
              startNow: true,
            ),
          ),
          icon: const Icon(Icons.play_arrow),
          label: Text('Запустити «${selected.name}»'),
        ),
      if (error != null) Text(error, textAlign: TextAlign.center),
    ];
  }

  Widget _buildTemplates() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 8,
      children: [
        for (final template in _templates)
          _TemplateCircle(
            template: template,
            isSelected: template.id == _selectedId,
            // Повторне натискання знімає вибір.
            onTap: () => setState(() {
              _selectedId = template.id == _selectedId ? null : template.id;
            }),
          ),
      ],
    ),
  );

  List<Widget> _buildMenu() => [
    if (_connection.hostedRoom != null)
      FilledButton(
        onPressed: () => _open(
          HostScreen(
            api: widget.api,
            session: widget.session,
            connection: _connection,
          ),
        ),
        child: const Text('Повернутися до кімнати'),
      )
    else
      FilledButton(
        onPressed: () => _open(
          ActivitiesScreen(
            api: widget.api,
            session: widget.session,
            connection: _connection,
          ),
        ),
        child: const Text('Покликати гостей'),
      ),
    FilledButton.tonal(
      onPressed: () => _open(
        RemoteScreen(
          api: widget.api,
          session: widget.session,
          connection: _connection,
        ),
      ),
      child: const Text('Пульт'),
    ),
    OutlinedButton(
      onPressed: () => _open(
        TemplatesScreen(
          api: widget.api,
          session: widget.session,
          connection: _connection,
        ),
      ),
      child: const Text('Шаблони'),
    ),
    OutlinedButton(
      onPressed: () => _open(
        QuizzesScreen(
          api: widget.api,
          session: widget.session,
          connection: _connection,
        ),
      ),
      child: const Text('Вікторини'),
    ),
    OutlinedButton(
      onPressed: () => _open(
        AddDeviceScreen(
          api: widget.api,
          session: widget.session,
          canScan: isAndroid,
        ),
      ),
      child: const Text('Додати пристрій'),
    ),
    if (widget.onOpenThisPc != null)
      OutlinedButton(
        onPressed: widget.onOpenThisPc,
        child: Text(thisDeviceLabel),
      ),
    Text(widget.session.email, textAlign: TextAlign.center),
  ];
}

/// Кругла кнопка шаблону з назвою під нею.
class _TemplateCircle extends StatelessWidget {
  const _TemplateCircle({
    required this.template,
    required this.isSelected,
    required this.onTap,
  });

  final Template template;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: isSelected,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          width: 88,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              spacing: 8,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: isSelected
                      ? colors.primary
                      : colors.primaryContainer,
                  foregroundColor: isSelected
                      ? colors.onPrimary
                      : colors.onPrimaryContainer,
                  child: Icon(sceneIcon(template.scene)),
                ),
                Text(
                  template.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
