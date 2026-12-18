import 'package:material_ui/material_ui.dart';

import '../device_action.dart';
import '../last_seen_text.dart';
import '../room_connection.dart';
import '../screen_widget.dart';
import 'device_dialogs.dart';
import 'launch_items_view.dart';
import 'sound_controls.dart';
import 'widget_form.dart';

/// Один ПК на пульті: назва, статус і кнопки команд.
class PcCard extends StatelessWidget {
  const PcCard({
    super.key,
    required this.pc,
    required this.onAction,
    required this.onOpenSite,
    required this.onRename,
    required this.onRemove,
  });

  final RemotePc pc;
  final ValueChanged<DeviceAction> onAction;
  final VoidCallback onOpenSite;
  final VoidCallback onRename;
  final VoidCallback onRemove;

  /// Кнопка без дії (null) стає сірою, тому офлайн-ПК команд не отримує.
  VoidCallback? _send(DeviceAction action) =>
      pc.isOnline ? () => onAction(action) : null;

  Future<void> _stop(
    BuildContext context,
    PowerCommand command,
    Future<bool> Function(BuildContext context, String name) confirm,
  ) async {
    final isConfirmed = await confirm(context, pc.name);
    // Поки вікно було відкрите, ПК міг зникнути зі списку.
    if (isConfirmed && context.mounted) onAction(PowerAction(command));
  }

  Future<void> _showWidget(BuildContext context) async {
    final widget = await Navigator.of(context).push(
      MaterialPageRoute<ScreenWidget>(
        builder: (_) =>
            WidgetSettingsScreen(deviceName: pc.name, items: pc.items),
      ),
    );
    if (widget != null && context.mounted) onAction(ShowWidgetAction(widget));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                pc.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Перейменувати',
              onPressed: onRename,
              icon: const Icon(Icons.edit),
            ),
            IconButton(
              tooltip: 'Видалити',
              onPressed: onRemove,
              icon: const Icon(Icons.delete),
            ),
          ],
        ),
        Text(
          pc.isOnline ? 'онлайн' : lastSeenText(pc.lastSeenAt, DateTime.now()),
        ),
        Row(
          spacing: 16,
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: pc.isOnline ? () => _showWidget(context) : null,
                child: const Text('Показати віджет'),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: _send(const ShowWidgetAction(null)),
                child: const Text('Сховати віджет'),
              ),
            ),
          ],
        ),
        // Телефон у ролі екрана решти команд не виконує.
        if (!pc.isScreenOnly) ..._buildCommands(context),
      ],
    );
  }

  List<Widget> _buildCommands(BuildContext context) => [
    FilledButton(
      onPressed: pc.isOnline ? onOpenSite : null,
      child: const Text('Відкрити сайт'),
    ),
    if (pc.items.isNotEmpty) ...[
      const Text('Програми й файли'),
      // Wrap переносить кнопки на новий рядок, коли бракує місця.
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in pc.items)
            OutlinedButton.icon(
              onPressed: _send(LaunchAction(item.kind, item.id)),
              icon: Icon(launchIcon(item.kind)),
              label: Text(item.name),
            ),
        ],
      ),
    ],
    Row(
      spacing: 16,
      children: [
        for (final (label, command) in [
          ('Назад', SlideCommand.previous),
          ('Вперед', SlideCommand.next),
        ])
          Expanded(
            child: FilledButton(
              onPressed: _send(SlidesAction(command)),
              child: Text(label),
            ),
          ),
      ],
    ),
    FilledButton(
      onPressed: _send(const SlidesAction(SlideCommand.black)),
      child: const Text('Чорний екран'),
    ),
    Text(
      'Натискайте лише під час показу слайдів: поза ним на ПК '
      'надрукується літера «b».',
      style: Theme.of(context).textTheme.bodySmall,
    ),
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 16,
      children: [
        for (final (label, icon, command) in [
          ('Попередній трек', Icons.skip_previous, MediaCommand.previous),
          ('Пауза або відтворення', Icons.play_arrow, MediaCommand.playPause),
          ('Наступний трек', Icons.skip_next, MediaCommand.next),
        ])
          IconButton.filled(
            tooltip: label,
            onPressed: _send(MediaAction(command)),
            icon: Icon(icon),
          ),
      ],
    ),
    SoundControls(sound: pc.isOnline ? pc.sound : null, onAction: onAction),
    OutlinedButton(
      onPressed: _send(const PowerAction(PowerCommand.lock)),
      child: const Text('Заблокувати'),
    ),
    Row(
      spacing: 16,
      children: [
        for (final (label, command, confirm) in [
          ('Сон', PowerCommand.sleep, confirmSleep),
          ('Вимкнути ПК', PowerCommand.shutdown, confirmShutdown),
        ])
          Expanded(
            child: OutlinedButton(
              onPressed: pc.isOnline
                  ? () => _stop(context, command, confirm)
                  : null,
              child: Text(label),
            ),
          ),
      ],
    ),
  ];
}
