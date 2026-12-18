import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../action_text.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../last_seen_text.dart';
import '../room_connection.dart';
import '../template.dart';
import '../template_run.dart';
import 'device_dialogs.dart';

/// Запуск шаблону наживо та журнал попередніх запусків.
class TemplateRunScreen extends StatefulWidget {
  const TemplateRunScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
    required this.template,
    required this.startNow,
  });

  final ApiClient api;
  final Session session;
  final RoomConnection connection;

  /// Уже збережений шаблон, тому в нього є номер.
  final Template template;

  /// Запустити одразу після відкриття екрана.
  final bool startNow;

  @override
  State<TemplateRunScreen> createState() => _TemplateRunScreenState();
}

class _TemplateRunScreenState extends State<TemplateRunScreen> {
  late final _id = widget.template.id!;

  /// null, доки журнал не завантажено.
  List<TemplateRun>? _saved;
  String? _error;

  /// Чекаємо на відповідь сервера про запуск або зупинку.
  bool _isSending = false;
  late Object _lastChange = _change;

  /// Запуск, який надіслав сервер через Socket.IO. Він новіший за журнал.
  TemplateRun? get _live => widget.connection.runs[_id];

  /// Коли це значення змінюється, журнал треба завантажити знову.
  /// Records порівнюються за вмістом, як кортежі в C#.
  Object get _change =>
      (widget.connection.isOnline, _live?.id, _live?.isRunning);

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_onConnectionChanged);
    _load();
    if (widget.startNow) {
      // Діалог можна показати лише після того, як екран намальовано.
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  void _onConnectionChanged() {
    final change = _change;
    if (change != _lastChange) {
      _lastChange = change;
      _load();
    }
    setState(() {});
  }

  Future<void> _load() async {
    String? error;
    List<TemplateRun>? runs;
    try {
      runs = await widget.api.listRuns(
        widget.session.serverUrl,
        widget.session.token,
        _id,
      );
    } on ApiException catch (exception) {
      error = exception.code;
    }
    if (!mounted) return;
    setState(() {
      _saved = runs ?? _saved;
      if (error != null) _error = 'Журнал: ${errorText(error)}';
    });
  }

  Future<void> _start() async {
    // Шаблон уже міг запустити інший пристрій: тоді лише показуємо його.
    if (_live?.isRunning ?? false) return;
    if (widget.template.stopsPc &&
        !await confirmTemplateRun(context, widget.template.name)) {
      return;
    }
    if (mounted) await _send(widget.connection.runTemplate);
  }

  Future<void> _send(Future<String?> Function(String id) request) async {
    setState(() {
      _isSending = true;
      _error = null;
    });
    final error = await request(_id);
    if (!mounted) return;
    setState(() {
      _isSending = false;
      if (error != null) _error = 'Помилка: ${errorText(error)}';
    });
  }

  @override
  void dispose() {
    widget.connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final saved = _saved;
    final runs = [
      ?live,
      for (final run in saved ?? const <TemplateRun>[])
        if (run.id != live?.id) run,
    ];
    final isOnline = widget.connection.isOnline;
    final canSend = isOnline && !_isSending;
    return Scaffold(
      appBar: AppBar(title: Text(widget.template.name)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (live?.isRunning ?? false)
              OutlinedButton(
                onPressed: canSend
                    ? () => _send(widget.connection.stopTemplate)
                    : null,
                child: const Text('Зупинити'),
              )
            else
              FilledButton(
                onPressed: canSend ? _start : null,
                child: const Text('Запустити'),
              ),
            if (_error ?? (isOnline ? null : widget.connection.message)
                case final String text)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(text, textAlign: TextAlign.center),
              ),
            const SizedBox(height: 24),
            Text('Запуски', style: Theme.of(context).textTheme.titleMedium),
            if (saved == null && live == null && _error == null)
              const Center(child: CircularProgressIndicator())
            else if (runs.isEmpty)
              const Text('Цей шаблон ще не запускали.'),
            for (final (index, run) in runs.indexed)
              ExpansionTile(
                // Ключ не дає новому запуску успадкувати чужу розгорнутість.
                key: ValueKey(run.id),
                initiallyExpanded: index == 0,
                tilePadding: EdgeInsets.zero,
                title: Text(run.stateText),
                subtitle: Text(
                  dateTimeText(run.startedAt) +
                      (run.isScheduled ? ', за розкладом' : ''),
                ),
                children: [for (final step in run.steps) _buildStep(step)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep(RunStep step) {
    final items = widget.connection.pcs
        .where((pc) => pc.deviceId == step.action.deviceId)
        .firstOrNull
        ?.items;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(switch (step.state) {
        RunStepState.pending => Icons.schedule,
        RunStepState.delay => Icons.hourglass_empty,
        RunStepState.waiting => Icons.wifi_find,
        RunStepState.running => Icons.play_arrow,
        RunStepState.done => Icons.check,
        RunStepState.failed => Icons.error_outline,
        RunStepState.skipped => Icons.skip_next,
      }),
      title: Text(actionText(step.action.action, items ?? const [])),
      subtitle: Text('${step.deviceName}: ${step.stateText}'),
    );
  }
}
