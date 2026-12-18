import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../error_text.dart';
import '../template.dart';
import 'device_dialogs.dart';

/// Дні й час, коли шаблон запускається сам. Повертає true після збереження.
class TemplateScheduleScreen extends StatefulWidget {
  const TemplateScheduleScreen({
    super.key,
    required this.template,
    required this.onSave,
  });

  final Template template;
  final Future<void> Function(TemplateSchedule schedule) onSave;

  @override
  State<TemplateScheduleScreen> createState() => _TemplateScheduleScreenState();
}

class _TemplateScheduleScreenState extends State<TemplateScheduleScreen> {
  late final _days = {...?widget.template.schedule?.days};
  late String _time = widget.template.schedule?.time ?? '08:00';
  late bool _isEnabled = widget.template.schedule?.isEnabled ?? true;
  bool _isSaving = false;
  String? _error;

  Future<void> _pickTime() async {
    final [hour, minute] = _time.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(hour), minute: int.parse(minute)),
      helpText: 'Час запуску',
      cancelText: 'Скасувати',
      confirmText: 'Готово',
      hourLabelText: 'Години',
      minuteLabelText: 'Хвилини',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    String two(int value) => value.toString().padLeft(2, '0');
    setState(() => _time = '${two(picked.hour)}:${two(picked.minute)}');
  }

  Future<void> _save() async {
    if (_days.isEmpty) {
      return setState(() => _error = 'Виберіть хоча б один день');
    }
    final template = widget.template;
    // Уночі підтвердити сон буде нікому, тому питаємо зараз.
    if (_isEnabled &&
        template.stopsPc &&
        !await confirmScheduledStop(context, template.name)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    String? error;
    try {
      await widget.onSave(
        TemplateSchedule(
          days: _days.toList()..sort(),
          time: _time,
          isEnabled: _isEnabled,
        ),
      );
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

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: Text('Розклад: ${widget.template.name}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Запускати за розкладом'),
              value: _isEnabled,
              onChanged: (value) => setState(() => _isEnabled = value),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, name) in TemplateSchedule.dayNames.indexed)
                  FilterChip(
                    label: Text(name),
                    selected: _days.contains(index + 1),
                    onSelected: (isSelected) => setState(() {
                      isSelected
                          ? _days.add(index + 1)
                          : _days.remove(index + 1);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule),
              label: Text('Час: $_time'),
            ),
            const SizedBox(height: 16),
            const Text(
              'Шаблон запускає сервер, тому телефон може бути вимкнений. '
              'Якщо в цей час не працював сам сервер, запуск пропускається.',
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _isSaving ? null : _save,
              child: const Text('Зберегти'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(error, textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    );
  }
}
