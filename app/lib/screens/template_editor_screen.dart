import 'package:material_ui/material_ui.dart';

import '../action_text.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../room_connection.dart';
import '../template.dart';
import 'device_dialogs.dart';
import 'template_action_screen.dart';

/// Створює або змінює шаблон. Повертає true, якщо його збережено.
class TemplateEditorScreen extends StatefulWidget {
  const TemplateEditorScreen({
    super.key,
    required this.template,
    required this.connection,
    required this.onSave,
  });

  /// null для нового шаблону. Приклад має дії, але ще не має номера.
  final Template? template;
  final RoomConnection connection;
  final Future<void> Function(Template template) onSave;

  @override
  State<TemplateEditorScreen> createState() => _TemplateEditorScreenState();
}

class _TemplateEditorScreenState extends State<TemplateEditorScreen> {
  late final _name = TextEditingController(text: widget.template?.name);
  late OfflinePolicy _policy =
      widget.template?.offlinePolicy ?? OfflinePolicy.skip;
  late RoomScene _scene = widget.template?.scene ?? RoomScene.day;
  late final List<TemplateAction> _actions = [...?widget.template?.actions];
  bool _isChanged = false;
  bool _isSaving = false;
  String? _error;

  void _change(VoidCallback change) => setState(() {
    change();
    _isChanged = true;
    _error = null;
  });

  Future<void> _editAction(int? index) async {
    final action = await Navigator.of(context).push(
      MaterialPageRoute<TemplateAction>(
        builder: (_) => TemplateActionScreen(
          initial: index == null ? null : _actions[index],
          connection: widget.connection,
        ),
      ),
    );
    if (action == null || !mounted) return;
    _change(() {
      if (index == null) {
        _actions.add(action);
      } else {
        _actions[index] = action;
      }
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final problem = switch (name.length) {
      0 || > 50 => 'Назва має містити від 1 до 50 символів',
      _ when _actions.isEmpty => 'Додайте хоча б одну дію',
      _ => null,
    };
    if (problem != null) return setState(() => _error = problem);

    final template = Template(
      id: widget.template?.id,
      name: name,
      offlinePolicy: _policy,
      scene: _scene,
      actions: _actions,
      schedule: widget.template?.schedule,
    );
    // Шаблон уже запускається сам, тому про сон питаємо під час збереження.
    if ((template.schedule?.isEnabled ?? false) &&
        template.stopsPc &&
        !await confirmScheduledStop(context, name)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    String? error;
    try {
      await widget.onSave(template);
    } on ApiException catch (exception) {
      error = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop(true);
    setState(() {
      _isSaving = false;
      _error = error;
    });
  }

  /// Людина натиснула «назад», а зміни ще не збережено.
  Future<void> _leave() async {
    if (_isSaving) return;
    final isConfirmed = await confirmDiscard(context);
    if (isConfirmed && mounted) Navigator.of(context).pop(false);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return PopScope(
      canPop: !_isChanged,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.template?.id == null ? 'Новий шаблон' : 'Зміна шаблону',
          ),
        ),
        body: SafeArea(
          // Перемальовує назви, коли ПК з'являється в мережі.
          child: ListenableBuilder(
            listenable: widget.connection,
            builder: (context, _) => ReorderableListView(
              padding: const EdgeInsets.all(24),
              // Власна ручка справа, щоб рядок можна було просто натиснути.
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) =>
                  _change(() => _actions.insert(to, _actions.removeAt(from))),
              header: _buildHeader(),
              footer: _buildFooter(error),
              children: [
                for (final (index, action) in _actions.indexed)
                  _buildAction(index, action),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      TextField(
        controller: _name,
        maxLength: 50,
        onChanged: (_) => _change(() {}),
        decoration: const InputDecoration(labelText: 'Назва шаблону'),
      ),
      const Text('Якщо пристрій офлайн:'),
      DropdownButton<OfflinePolicy>(
        isExpanded: true,
        value: _policy,
        onChanged: (policy) => _change(() => _policy = policy ?? _policy),
        items: [
          for (final policy in OfflinePolicy.values)
            DropdownMenuItem(value: policy, child: Text(policy.label)),
        ],
      ),
      const Text('Вигляд кімнати:'),
      DropdownButton<RoomScene>(
        isExpanded: true,
        value: _scene,
        onChanged: (scene) => _change(() => _scene = scene ?? _scene),
        items: [
          for (final scene in RoomScene.values)
            DropdownMenuItem(value: scene, child: Text(scene.label)),
        ],
      ),
      Text('Дії', style: Theme.of(context).textTheme.titleMedium),
    ],
  );

  Widget _buildAction(int index, TemplateAction item) {
    final pc = widget.connection.pcs
        .where((pc) => pc.deviceId == item.deviceId)
        .firstOrNull;
    final delay = item.delaySeconds == 0
        ? ''
        : ', пауза ${item.delaySeconds} с';
    return ListTile(
      key: ObjectKey(item),
      contentPadding: EdgeInsets.zero,
      title: Text(actionText(item.action, pc?.items ?? const [])),
      subtitle: Text('${pc?.name ?? 'Пристрій'}$delay'),
      onTap: () => _editAction(index),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Прибрати дію',
            onPressed: () => _change(() => _actions.removeAt(index)),
            icon: const Icon(Icons.delete),
          ),
          ReorderableDragStartListener(
            index: index,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.drag_handle, semanticLabel: 'Перетягнути'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(String? error) {
    final hasPcs = widget.connection.pcs.isNotEmpty;
    final isFull = _actions.length >= Template.maxActions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const SizedBox.shrink(),
        if (!hasPcs)
          Text(
            widget.connection.isOnline
                ? 'Спершу підключіть хоча б один ПК.'
                : 'Чекаю на список пристроїв…',
            textAlign: TextAlign.center,
          ),
        OutlinedButton(
          onPressed: hasPcs && !isFull ? () => _editAction(null) : null,
          child: const Text('Додати дію'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: const Text('Зберегти'),
        ),
        if (error != null) Text(error, textAlign: TextAlign.center),
      ],
    );
  }
}
