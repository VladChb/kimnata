import 'package:material_ui/material_ui.dart';

/// Питає нову назву. Повертає null, якщо людина передумала.
Future<String?> askName(BuildContext context, String currentName) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
        title: 'Нова назва',
        initial: currentName,
        maxLength: 50,
        button: 'Зберегти',
        findProblem: (text) => text.isEmpty ? 'Напишіть назву' : null,
      ),
    );

/// Питає, про що збирати слова. Повертає null, якщо людина передумала.
Future<String?> askWordsTopic(BuildContext context) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(
    title: 'Про що запитати?',
    hint: 'Наприклад: Яким був цей рік?',
    maxLength: 300,
    button: 'Відкрити кімнату',
    findProblem: (text) => text.isEmpty ? 'Напишіть питання' : null,
  ),
);

/// Питає варіанти для колеса. Порожній список: крутимо імена учасників.
Future<List<String>?> askWheelOptions(BuildContext context) async {
  final text = await showDialog<String>(
    context: context,
    builder: (_) => _TextDialog(
      title: 'Що на колесі?',
      note:
          'Кожен варіант пишіть з нового рядка. '
          'Порожнє поле — на колесі будуть імена учасників.',
      maxLines: 6,
      button: 'Відкрити кімнату',
      findProblem: (text) => _findWheelProblem(_splitLines(text)),
    ),
  );
  return text == null ? null : _splitLines(text);
}

List<String> _splitLines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

String? _findWheelProblem(List<String> options) {
  final unique = {for (final option in options) option.toLowerCase()};
  return options.length == 1
      ? 'Потрібно щонайменше 2 варіанти'
      : options.length > 30
      ? 'Не більше 30 варіантів'
      : options.any((option) => option.length > 40)
      ? 'Варіант має бути не довший за 40 символів'
      : unique.length < options.length
      ? 'Варіанти не мають повторюватися'
      : null;
}

Future<bool> confirmDeviceRemoval(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Видалити «$name»?',
      text:
          'ПК одразу від\'єднається. Щоб керувати ним знову, '
          'його доведеться підключити за новим кодом.',
      button: 'Видалити',
    );

Future<bool> confirmSleep(BuildContext context, String name) => _confirm(
  context,
  title: 'Приспати «$name»?',
  text: 'Розбудити ПК можна буде лише вручну.',
  button: 'Приспати',
);

Future<bool> confirmShutdown(BuildContext context, String name) => _confirm(
  context,
  title: 'Вимкнути «$name»?',
  text: 'Збережіть роботу на ПК. Увімкнути його можна буде лише вручну.',
  button: 'Вимкнути',
);

Future<bool> confirmTemplateRun(BuildContext context, String name) => _confirm(
  context,
  title: 'Запустити «$name»?',
  text:
      'Шаблон присипляє або вимикає ПК. Збережіть роботу на них. '
      'Увімкнути ПК можна буде лише вручну.',
  button: 'Запустити',
);

Future<bool> confirmScheduledStop(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Дозволити «$name» за розкладом?',
      text:
          'Шаблон присиплятиме або вимикатиме ПК сам, без запитання. '
          'Незбережену роботу може бути втрачено.',
      button: 'Дозволити',
    );

Future<bool> confirmTemplateRemoval(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Видалити «$name»?',
      text: 'Шаблон і його журнал зникнуть назавжди. Пристрої лишаться.',
      button: 'Видалити',
    );

Future<bool> confirmQuizRemoval(BuildContext context, String name) => _confirm(
  context,
  title: 'Видалити «$name»?',
  text: 'Вікторина та всі її питання зникнуть назавжди.',
  button: 'Видалити',
);

Future<bool> confirmSessionRemoval(BuildContext context, String name) =>
    _confirm(
      context,
      title: 'Видалити «$name»?',
      text:
          'Імена учасників, відповіді та результати зникнуть назавжди. '
          'Повернути їх не можна.',
      button: 'Видалити',
    );

/// [text] пояснює, що станеться з результатами.
Future<bool> confirmRoomClosing(BuildContext context, String text) => _confirm(
  context,
  title: 'Закрити кімнату?',
  text: text,
  button: 'Закрити кімнату',
);

Future<bool> confirmDiscard(BuildContext context) => _confirm(
  context,
  title: 'Вийти без збереження?',
  text: 'Незбережені зміни буде втрачено.',
  button: 'Вийти',
);

/// Повертає true, лише якщо людина натиснула [button].
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String button,
}) async {
  final isConfirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Скасувати'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(button),
        ),
      ],
    ),
  );
  // Натискання повз вікно закриває його без відповіді.
  return isConfirmed ?? false;
}

/// Вікно з одним полем. Повертає текст без зайвих пробілів по краях.
class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.button,
    required this.findProblem,
    this.initial = '',
    this.note,
    this.hint,
    this.maxLength,
    this.maxLines = 1,
  });

  final String title;
  final String button;

  /// Повертає підказку або null, якщо текст підходить.
  final String? Function(String text) findProblem;
  final String initial;
  final String? note;
  final String? hint;
  final int? maxLength;
  final int maxLines;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _problem;

  void _done() {
    final text = _controller.text.trim();
    final problem = widget.findProblem(text);
    if (problem == null) return Navigator.of(context).pop(text);
    setState(() => _problem = problem);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          if (note != null) Text(note),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: widget.maxLength,
            minLines: widget.maxLines == 1 ? null : 3,
            maxLines: widget.maxLines,
            decoration: InputDecoration(
              hintText: widget.hint,
              errorText: _problem,
            ),
            // У полі на кілька рядків Enter починає новий рядок.
            onSubmitted: widget.maxLines == 1 ? (_) => _done() : null,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Скасувати'),
        ),
        TextButton(onPressed: _done, child: Text(widget.button)),
      ],
    );
  }
}
