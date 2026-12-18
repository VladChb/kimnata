import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../room_connection.dart';
import '../template.dart';
import 'device_dialogs.dart';
import 'template_editor_screen.dart';

/// Список шаблонів власника.
class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({
    super.key,
    required this.api,
    required this.session,
    required this.connection,
  });

  final ApiClient api;
  final Session session;

  /// Звідси беремо назви ПК та їхні програми й файли.
  final RoomConnection connection;

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  /// null, доки список не завантажено.
  List<Template>? _templates;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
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
                subtitle: Text('Дій: ${template.actions.length}'),
                onTap: () => _edit(template),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Копіювати',
                      onPressed: () => _copy(template.id!),
                      icon: const Icon(Icons.copy),
                    ),
                    IconButton(
                      tooltip: 'Видалити',
                      onPressed: () => _remove(template),
                      icon: const Icon(Icons.delete),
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
