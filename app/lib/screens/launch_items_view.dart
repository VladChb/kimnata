import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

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

/// Вибирає фото на телефоні. Android дає лише тимчасову копію,
/// тому переносимо її в папку застосунку.
Future<String?> pickPhotoPath(LaunchKind _) async {
  final photo = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: 'Фото',
        extensions: LaunchItems.photoExtensions.toList(),
        mimeTypes: const ['image/*'],
      ),
    ],
  );
  if (photo == null) return null;
  final support = await getApplicationSupportDirectory();
  // Окрема папка, щоб фото з однаковими назвами не замінили одне одне.
  final folder = Directory('${support.path}/photos/${const Uuid().v4()}');
  await folder.create(recursive: true);
  final path = '${folder.path}/${photo.name}';
  await photo.saveTo(path);
  return path;
}

/// Список програм і файлів на екрані «Цей ПК».
class LaunchItemsView extends StatefulWidget {
  const LaunchItemsView({
    super.key,
    required this.launchItems,
    this.pick = pickLaunchPath,
    this.photosOnly = false,
  });

  final LaunchItems launchItems;

  /// У тестах замінює системне вікно вибору.
  final Future<String?> Function(LaunchKind kind) pick;

  /// Телефон показує лише фото, програм і документів не відкриває.
  final bool photosOnly;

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

  Future<void> _remove(LaunchItem item) async {
    await _change(widget.launchItems.remove(item.id));
    // На телефоні це наша копія, тому видаляємо і її. Файли на ПК не чіпаємо.
    final isRemoved = !widget.launchItems.items.contains(item);
    if (!widget.photosOnly || !isRemoved) return;
    try {
      await File(item.path).parent.delete(recursive: true);
    } on FileSystemException {
      // Копії вже немає.
    }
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
            widget.photosOnly
                ? 'Фото для показу'
                : 'Програми й файли для пульта',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (widget.launchItems.items.isEmpty)
            Text(
              widget.photosOnly
                  ? 'Додайте фото, які хочете показувати на цьому екрані.'
                  : 'Додайте те, що хочете відкривати з телефона. '
                        'Фото можна ще й показати на весь екран.',
            ),
          for (final item in widget.launchItems.items) _buildItem(item),
          Row(
            spacing: 16,
            children: [
              for (final (label, kind) in [
                if (!widget.photosOnly) ('Додати програму', LaunchKind.app),
                (
                  widget.photosOnly ? 'Додати фото' : 'Додати файл',
                  LaunchKind.file,
                ),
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
            if (!widget.photosOnly)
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
        onPressed: () => _remove(item),
        icon: const Icon(Icons.delete),
      ),
    ],
  );
}
