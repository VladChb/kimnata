import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../file_saver.dart';
import '../room_connection.dart';
import '../template.dart';
import '../template_examples.dart';
import '../template_file.dart';
import 'device_dialogs.dart';
import 'room_view.dart';
import 'template_editor_screen.dart';
import 'template_import_screen.dart';
import 'template_run_screen.dart';
import 'template_schedule_screen.dart';

/// Список шаблонів власника.
class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
    this.save = saveJsonFile,
    this.pick = pickTemplateFile,
  });

  final ApiClient api;
  final Session session;

  /// Звідси беремо назви ПК та їхні програми й файли.
  final RoomConnection connection;

  /// У тестах замінюють системні вікна збереження й вибору файлу.
  final Future<bool> Function(String name, Uint8List bytes) save;
  final Future<Uint8List?> Function() pick;

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  /// null, доки список не завантажено.
  List<Template>? _templates;
  String? _error;
  bool _wasOnline = false;

  @override
  void initState() {
    super.initState();
    _wasOnline = widget.connection.isOnline;
    widget.connection.addListener(_onConnectionChanged);
    _load();
  }

  /// Зв'язок повернувся: замінюємо збережену копію свіжим списком.
  void _onConnectionChanged() {
    final isOnline = widget.connection.isOnline;
    if (isOnline && !_wasOnline) _load();
    _wasOnline = isOnline;
  }

  @override
  void dispose() {
    widget.connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  /// Виконує [change], якщо вона є, і завантажує свіжий список.
  Future<void> _load([Future<void> Function()? change]) async {
    final Session(:serverUrl, :token) = widget.session;
    String? error;
    try {
      await change?.call();
      _templates = await widget.api.listTemplates(serverUrl, token);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
      if (exception.code == 'server_unavailable' && _templates == null) {
        _templates = widget.api.cachedTemplates();
        if (_templates != null) error = '$error\n$savedCopyNote';
      }
    }
    if (mounted) setState(() => _error = error);
  }

  Future<void> _edit(Template? template) async {
    final isSaved = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => TemplateEditorScreen(
          template: template,
          connection: widget.connection,
          onSave: (template) => widget.api.saveTemplate(
            widget.session.serverUrl,
            widget.session.token,
            template,
          ),
        ),
      ),
    );
    if (isSaved ?? false) await _load();
  }

  void _tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _export(Template template) async {
    final bytes = TemplateFile.encode(template, widget.connection.pcs);
    try {
      if (await widget.save(templateFileName(template.name), bytes)) {
        _tell('Шаблон збережено у файл');
      }
    } on Exception {
      _tell('Не вдалося записати файл');
    }
  }

  /// Файл → вибір пристроїв → редактор. Зберігає шаблон лише людина.
  Future<void> _import() async {
    TemplateFile? file;
    try {
      final bytes = await widget.pick();
      if (bytes == null) return;
      file = TemplateFile.tryParse(bytes);
    } on Exception {
      file = null;
    }
    if (!mounted) return;
    if (file == null) return _tell('Це не файл шаблону, або його пошкоджено');
    final chosen = file;
    final template = await Navigator.of(context).push(
      MaterialPageRoute<Template>(
        builder: (_) =>
            TemplateImportScreen(file: chosen, connection: widget.connection),
      ),
    );
    if (template != null && mounted) await _edit(template);
  }

  Future<void> _editSchedule(Template template) async {
    final isSaved = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => TemplateScheduleScreen(
          template: template,
          onSave: (schedule) => widget.api.saveSchedule(
            widget.session.serverUrl,
            widget.session.token,
            template.id!,
            schedule,
          ),
        ),
      ),
    );
    if (isSaved ?? false) await _load();
  }

  void _openRuns(Template template, {required bool startNow}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplateRunScreen(
          api: widget.api,
          session: widget.session,
          connection: widget.connection,
          template: template,
          startNow: startNow,
        ),
      ),
    );
  }

  Future<void> _copy(String id) => _load(
    () => widget.api.copyTemplate(
      widget.session.serverUrl,
      widget.session.token,
      id,
    ),
  );

  Future<void> _remove(Template template) async {
    if (!await confirmTemplateRemoval(context, template.name)) return;
    await _load(
      () => widget.api.removeTemplate(
        widget.session.serverUrl,
        widget.session.token,
        template.id!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final templates = _templates;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Шаблони')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            FilledButton(
              onPressed: () => _edit(null),
              child: const Text('Створити шаблон'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _import,
              child: const Text('Відкрити з файлу'),
            ),
            const SizedBox(height: 16),
            const Text('Готові приклади'),
            const SizedBox(height: 8),
            // Прикладам потрібен список пристроїв, який надсилає сервер.
            ListenableBuilder(
              listenable: widget.connection,
              builder: (context, _) => Wrap(
                spacing: 8,
                children: [
                  for (final scene in exampleScenes)
                    ActionChip(
                      avatar: Icon(sceneIcon(scene)),
                      label: Text(scene.label),
                      onPressed: widget.connection.pcs.isEmpty
                          ? null
                          : () => _edit(
                              exampleTemplate(scene, widget.connection.pcs),
                            ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (error != null) ...[
              Text(error, textAlign: TextAlign.center),
              TextButton(
                onPressed: _load,
                child: const Text('Спробувати ще раз'),
              ),
            ] else if (templates == null)
              const Center(child: CircularProgressIndicator()),
            if (templates != null && templates.isEmpty)
              const Text(
                'Шаблон виконує кілька дій на різних ПК однією кнопкою.',
                textAlign: TextAlign.center,
              ),
            for (final template in templates ?? const <Template>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(template.name),
                subtitle: Text(
                  'Дій: ${template.actions.length}'
                  '${switch (template.schedule) {
                    TemplateSchedule(isEnabled: true, :final text) => ' · $text',
                    _ => '',
                  }}',
                ),
                onTap: () => _edit(template),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Запустити',
                      onPressed: () => _openRuns(template, startNow: true),
                      icon: const Icon(Icons.play_arrow),
                    ),
                    PopupMenuButton<VoidCallback>(
                      tooltip: 'Ще',
                      onSelected: (action) => action(),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: () => _openRuns(template, startNow: false),
                          child: const Text('Журнал'),
                        ),
                        PopupMenuItem(
                          value: () => _editSchedule(template),
                          child: const Text('Розклад'),
                        ),
                        PopupMenuItem(
                          value: () => _copy(template.id!),
                          child: const Text('Копіювати'),
                        ),
                        PopupMenuItem(
                          value: () => _export(template),
                          child: const Text('Зберегти у файл'),
                        ),
                        PopupMenuItem(
                          value: () => _remove(template),
                          child: const Text('Видалити'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
