import 'package:material_ui/material_ui.dart';

import '../device_action.dart';
import '../room_connection.dart';
import '../screen_widget.dart';
import '../template.dart';
import '../template_file.dart';

/// Питає, який ваш пристрій замінить кожен пристрій із файлу.
/// Повертає шаблон, який ще не збережено.
class TemplateImportScreen extends StatefulWidget {
  const TemplateImportScreen({
    super.key,
    required this.file,
    required this.connection,
  });

  final TemplateFile file;
  final RoomConnection connection;

  @override
  State<TemplateImportScreen> createState() => _TemplateImportScreenState();
}

class _TemplateImportScreenState extends State<TemplateImportScreen> {
  /// Вибрані пристрої. Якщо назва збігається, вибираємо одразу.
  late final List<String?> _ids = [
    for (final name in widget.file.deviceNames)
      widget.connection.pcs
          .where((pc) => pc.name == name)
          .firstOrNull
          ?.deviceId,
  ];

  /// Програми, файли й фото з цього шаблону, яких немає на вибраних пристроях.
  int _countMissing(List<RemotePc> pcs) => widget.file.actions.where((item) {
    final itemId = switch (item.action) {
      LaunchAction(:final id) => id,
      ShowWidgetAction(widget: PhotoWidget(:final fileId)) => fileId,
      _ => null,
    };
    if (itemId == null) return false;
    final pc = pcs.where((pc) => pc.deviceId == _ids[item.device]).firstOrNull;
    return pc == null || !pc.items.any((item) => item.id == itemId);
  }).length;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Шаблон із файлу')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.connection,
        builder: (context, _) {
          final pcs = widget.connection.pcs;
          final file = widget.file;
          // Пристрій могли видалити, поки екран відкрито.
          final isListed = [
            for (final id in _ids) pcs.any((pc) => pc.deviceId == id),
          ];
          final missing = _countMissing(pcs);
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(file.name, style: Theme.of(context).textTheme.headlineSmall),
              Text('Дій: ${file.actions.length}'),
              const SizedBox(height: 16),
              const Text('Виберіть, який ваш пристрій виконає ці дії.'),
              if (pcs.isEmpty) const Text('Спершу підключіть хоча б один ПК.'),
              for (final (index, name) in file.deviceNames.indexed) ...[
                const SizedBox(height: 16),
                Text('«$name» у файлі'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: isListed[index] ? _ids[index] : null,
                  hint: const Text('Виберіть пристрій'),
                  onChanged: (id) => setState(() => _ids[index] = id),
                  items: [
                    for (final pc in pcs)
                      DropdownMenuItem(
                        value: pc.deviceId,
                        child: Text(pc.name),
                      ),
                  ],
                ),
              ],
              if (missing > 0 && !isListed.contains(false)) ...[
                const SizedBox(height: 16),
                Text(
                  'Дій, для яких на вибраних пристроях немає програми, файлу '
                  'чи фото: $missing. Замініть їх у редакторі.',
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: isListed.contains(false)
                    ? null
                    : () => Navigator.of(context).pop<Template>(
                        file.toTemplate([for (final id in _ids) id!]),
                      ),
                child: const Text('Далі'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
