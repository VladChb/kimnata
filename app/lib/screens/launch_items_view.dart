import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../device_action.dart';
import '../error_text.dart';
import '../launch_items.dart';
import 'device_dialogs.dart';

IconData launchIcon(LaunchKind kind) => switch (kind) {
  LaunchKind.app => Icons.apps,
  LaunchKind.file => Icons.description,
};

/// Показує системне вікно вибору. Повертає null, якщо людина передумала.
Future<String?> pickLaunchPath(LaunchKind kind) async {
  final file = await switch (kind) {
    LaunchKind.file => openFile(),
    LaunchKind.app => openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Програми',
          extensions: LaunchItems.appExtensions.toList(),
        ),
      ],
      // Тут Ubuntu зберігає ярлики встановлених програм.
      initialDirectory: Platform.isLinux ? '/usr/share/applications' : null,
    ),
  };
  return file?.path;
}

/// Список програм і файлів на екрані «Цей ПК».
class LaunchItemsView extends StatefulWidget {
  const LaunchItemsView({
    super.key,
    required this.launchItems,
    this.pick = pickLaunchPath,
  });

  final LaunchItems launchItems;

  /// У тестах замінює системне вікно вибору.
  final Future<String?> Function(LaunchKind kind) pick;

  @override
  State<LaunchItemsView> createState() => _LaunchItemsViewState();
}

class _LaunchItemsViewState extends State<LaunchItemsView> {
  String? _error;

  Future<void> _add(LaunchKind kind) async {
    final path = await widget.pick(kind);
    if (path != null) await _change(widget.launchItems.add(kind, path));
  }

  Future<void> _rename(LaunchItem item) async {
    final name = await askName(context, item.name);
    if (name != null) await _change(widget.launchItems.rename(item.id, name));
  }

  Future<void> _change(Future<String?> change) async {
    final error = await change;
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return ListenableBuilder(
      listenable: widget.launchItems,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            'Програми й файли для пульта',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (widget.launchItems.items.isEmpty)
            const Text('Додайте те, що хочете відкривати з телефона.'),
          for (final item in widget.launchItems.items) _buildItem(item),
          Row(
            spacing: 16,
            children: [
              for (final (label, kind) in [
                ('Додати програму', LaunchKind.app),
                ('Додати файл', LaunchKind.file),
              ])
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _add(kind),
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                ),
            ],
          ),
          if (error != null) Text('Помилка: ${errorText(error)}'),
        ],
      ),
    );
  }

  Widget _buildItem(LaunchItem item) => Row(
    spacing: 8,
    children: [
      Icon(launchIcon(item.kind)),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.name),
            Text(item.path, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Перейменувати',
        onPressed: () => _rename(item),
        icon: const Icon(Icons.edit),
      ),
      IconButton(
        tooltip: 'Прибрати зі списку',
        onPressed: () => _change(widget.launchItems.remove(item.id)),
        icon: const Icon(Icons.delete),
      ),
    ],
  );
}
