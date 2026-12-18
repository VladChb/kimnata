import 'package:material_ui/material_ui.dart';

import '../action_text.dart';
import '../device_action.dart';
import '../room_connection.dart';
import '../screen_widget.dart';
import '../template.dart';
import 'widget_form.dart';

const _siteChoice = 'Відкрити сайт';
const _launchChoice = 'Програма або файл';
const _volumeChoice = 'Гучність';
const _widgetChoice = 'Показати віджет';

const _hideWidget = ShowWidgetAction(null);
const _showSession = ShowSessionAction();

/// Дії без параметрів. Ключ — їхня назва у списку.
final _simpleActions = {
  for (final action in [
    for (final command in SlideCommand.values) SlidesAction(command),
    for (final command in MediaCommand.values) MediaAction(command),
    const MuteAction(true),
    const MuteAction(false),
    for (final command in PowerCommand.values) PowerAction(command),
    _hideWidget,
    _showSession,
  ])
    actionText(action, const []): action,
};

/// Вибір однієї дії шаблону. Повертає TemplateAction або null.
class TemplateActionScreen extends StatefulWidget {
  const TemplateActionScreen({
    super.key,
    required this.initial,
    required this.connection,
  });

  /// null для нової дії.
  final TemplateAction? initial;
  final RoomConnection connection;

  @override
  State<TemplateActionScreen> createState() => _TemplateActionScreenState();
}

class _TemplateActionScreenState extends State<TemplateActionScreen> {
  late String? _deviceId = widget.initial?.deviceId ?? _onlyPcId();
  String _choice = _siteChoice;
  final _site = TextEditingController(text: 'https://');
  LaunchAction? _launch;
  double _level = 50;

  /// null, доки форму віджета не заповнено.
  ScreenWidget? _widget = ScreenWidget.defaultClock;
  late final _delay = TextEditingController(
    text: '${widget.initial?.delaySeconds ?? 0}',
  );
  String? _error;

  @override
  void initState() {
    super.initState();
    switch (widget.initial?.action) {
      case null:
        break;
      case OpenUrlAction(:final url):
        _site.text = url.toString();
      case final LaunchAction action:
        _choice = _launchChoice;
        _launch = action;
      case VolumeAction(:final level):
        _choice = _volumeChoice;
        _level = level.toDouble();
      case ShowWidgetAction(:final widget?):
        _choice = _widgetChoice;
        _widget = widget;
      case final action:
        _choice = actionText(action, const []);
    }
    _fixChoice();
  }

  bool get _isScreenOnly => widget.connection.pcs.any(
    (pc) => pc.deviceId == _deviceId && pc.isScreenOnly,
  );

  List<String> get _choices => [
    if (!_isScreenOnly) ...[_siteChoice, _launchChoice, _volumeChoice],
    _widgetChoice,
    // Телефон і планшет уміють лише показувати.
    for (final MapEntry(key: text, value: action) in _simpleActions.entries)
      if (!_isScreenOnly || action == _hideWidget || action == _showSession)
        text,
  ];

  /// Вибраний пристрій може не вміти того, що було вибрано раніше.
  void _fixChoice() {
    if (!_choices.contains(_choice)) _choice = _widgetChoice;
  }

  /// Якщо ПК один, вибирати не треба.
  String? _onlyPcId() {
    final pcs = widget.connection.pcs;
    return pcs.length == 1 ? pcs.single.deviceId : null;
  }

  void _done() {
    final deviceId = _deviceId;
    final delay = int.tryParse(_delay.text.trim());
    final action = switch (_choice) {
      _siteChoice => OpenUrlAction.tryCreate(_site.text.trim()),
      _launchChoice => _launch,
      _volumeChoice => VolumeAction(_level.round()),
      _widgetChoice => switch (_widget) {
        final widget? => ShowWidgetAction(widget),
        null => null,
      },
      _ => _simpleActions[_choice],
    };
    if (deviceId == null) return _fail('Виберіть пристрій');
    if (action == null) {
      return _fail(switch (_choice) {
        _siteChoice => 'Адреса має починатися з https://',
        _widgetChoice => 'Заповніть налаштування віджета',
        _ => 'Виберіть програму або файл',
      });
    }
    if (delay == null || delay < 0 || delay > TemplateAction.maxDelaySeconds) {
      return _fail('Пауза має бути цілим числом від 0 до 3600 секунд');
    }
    Navigator.of(context).pop(
      TemplateAction(deviceId: deviceId, delaySeconds: delay, action: action),
    );
  }

  void _fail(String text) => setState(() => _error = text);

  @override
  void dispose() {
    _site.dispose();
    _delay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Дія')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.connection,
          builder: (context, _) {
            final pcs = widget.connection.pcs;
            final pc = pcs.where((pc) => pc.deviceId == _deviceId).firstOrNull;
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text('Пристрій'),
                DropdownButton<String>(
                  isExpanded: true,
                  // Значення має бути у списку, інакше Flutter видасть помилку.
                  value: pc?.deviceId,
                  hint: const Text('Виберіть пристрій'),
                  onChanged: (id) => setState(() {
                    // Програми й файли в кожного ПК свої.
                    if (id != _deviceId) {
                      _launch = null;
                      if (_widget is! ClockWidget && _widget is! TimerWidget) {
                        _widget = ScreenWidget.defaultClock;
                      }
                    }
                    _deviceId = id;
                    _fixChoice();
                    _error = null;
                  }),
                  items: [
                    for (final pc in pcs)
                      DropdownMenuItem(
                        value: pc.deviceId,
                        child: Text(
                          pc.isOnline ? pc.name : '${pc.name} (офлайн)',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Що зробити'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _choice,
                  onChanged: (choice) => setState(() {
                    _choice = choice ?? _choice;
                    _error = null;
                  }),
                  items: [
                    for (final choice in _choices)
                      DropdownMenuItem(value: choice, child: Text(choice)),
                  ],
                ),
                const SizedBox(height: 16),
                ..._buildParameters(pc),
                TextField(
                  controller: _delay,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Пауза перед дією, секунд',
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: _done, child: const Text('Готово')),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(error, textAlign: TextAlign.center),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildParameters(RemotePc? pc) => switch (_choice) {
    _siteChoice => [
      TextField(
        controller: _site,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: const InputDecoration(labelText: 'Адреса сайту'),
      ),
      const SizedBox(height: 16),
    ],
    _volumeChoice => [
      Text('Гучність: ${_level.round()}'),
      Slider(
        value: _level,
        max: 100,
        onChanged: (value) => setState(() => _level = value),
      ),
    ],
    _widgetChoice => [
      WidgetForm(
        // Інший пристрій має інші фото, тому форму створюємо заново.
        key: ValueKey(_deviceId),
        initial: _widget ?? ScreenWidget.defaultClock,
        items: pc?.items ?? const [],
        onChanged: (widget) => setState(() => _widget = widget),
      ),
      const SizedBox(height: 16),
    ],
    _launchChoice => [..._buildLaunch(pc), const SizedBox(height: 16)],
    _ => const [],
  };

  List<Widget> _buildLaunch(RemotePc? pc) {
    final items = pc?.items ?? const <RemoteItem>[];
    final launch = _launch;
    final selected = items
        .where((item) => item.id == launch?.id && item.kind == launch?.kind)
        .firstOrNull;
    return [
      // Збережений запис, якого зараз не видно, лишається вибраним.
      if (launch != null && selected == null) Text(actionText(launch, items)),
      if (items.isEmpty)
        Text(switch (pc) {
          null => 'Спершу виберіть пристрій.',
          _ when !pc.isOnline =>
            'ПК офлайн. Його список видно, лише коли він онлайн.',
          _ => 'На цьому ПК ще немає програм і файлів у списку.',
        })
      else
        DropdownButton<String>(
          isExpanded: true,
          value: selected?.id,
          hint: const Text('Виберіть програму або файл'),
          onChanged: (id) => setState(() {
            final item = items.firstWhere((item) => item.id == id);
            _launch = LaunchAction(item.kind, item.id);
          }),
          items: [
            for (final item in items)
              DropdownMenuItem(value: item.id, child: Text(item.name)),
          ],
        ),
    ];
  }
}
