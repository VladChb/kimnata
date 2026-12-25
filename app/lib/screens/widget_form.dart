import 'package:material_ui/material_ui.dart';

import '../room_connection.dart';
import '../screen_widget.dart';
import 'widget_view.dart';

/// Кольори дизайну «Жива кімната».
const widgetColors = {
  'Білий': 0xFFFFFF,
  'Світлий': 0xFFE9D2,
  'Жовтий': 0xFFC04D,
  'Кораловий': 0xF0765A,
  'Блакитний': 0x7CC3E3,
  'Бузковий': 0xCFC4E8,
  'Темно-фіолетовий': 0x2B1D45,
  'Чорний': 0x000000,
};

enum _Kind {
  clock('Годинник'),
  timer('Таймер'),
  calendar('Календар'),
  weather('Погода'),
  photo('Фото');

  const _Kind(this.label);

  final String label;
}

/// Налаштування віджета: вид, колір, фон і розмір.
class WidgetForm extends StatefulWidget {
  const WidgetForm({
    super.key,
    required this.initial,
    required this.items,
    required this.onChanged,
  });

  final ScreenWidget initial;

  /// Список файлів пристрою, звідси беремо зображення.
  final List<RemoteItem> items;

  /// null означає, що форму ще не заповнено.
  final ValueChanged<ScreenWidget?> onChanged;

  @override
  State<WidgetForm> createState() => _WidgetFormState();
}

class _WidgetFormState extends State<WidgetForm> {
  late _Kind _kind;
  late int _background = widget.initial.background;
  late WidgetSize _size = widget.initial.size;
  int _color = ScreenWidget.defaultClock.color;
  final _minutes = TextEditingController(text: '10');
  final _city = TextEditingController();
  String? _fileId;

  @override
  void initState() {
    super.initState();
    switch (widget.initial) {
      case ClockWidget(:final color):
        _kind = _Kind.clock;
        _color = color;
      case TimerWidget(:final seconds, :final color):
        _kind = _Kind.timer;
        _color = color;
        _minutes.text = '${(seconds / 60).ceil()}';
      case CalendarWidget(:final color):
        _kind = _Kind.calendar;
        _color = color;
      case WeatherWidget(:final city, :final color):
        _kind = _Kind.weather;
        _color = color;
        _city.text = city;
      case PhotoWidget(:final fileId):
        _kind = _Kind.photo;
        _fileId = fileId;
    }
  }

  ScreenWidget? get _value {
    switch (_kind) {
      case _Kind.clock:
        return ClockWidget(color: _color, background: _background, size: _size);
      case _Kind.timer:
        final minutes = int.tryParse(_minutes.text.trim());
        if (minutes == null || minutes < 1) return null;
        if (minutes * 60 > TimerWidget.maxSeconds) return null;
        return TimerWidget(
          seconds: minutes * 60,
          color: _color,
          background: _background,
          size: _size,
        );
      case _Kind.calendar:
        return CalendarWidget(
          color: _color,
          background: _background,
          size: _size,
        );
      case _Kind.weather:
        final city = _city.text.trim();
        if (!WeatherWidget.isCity(city)) return null;
        return WeatherWidget(
          city: city,
          color: _color,
          background: _background,
          size: _size,
        );
      case _Kind.photo:
        final fileId = _fileId;
        if (fileId == null) return null;
        return PhotoWidget(
          fileId: fileId,
          background: _background,
          size: _size,
        );
    }
  }

  void _change(VoidCallback change) {
    setState(change);
    widget.onChanged(_value);
  }

  @override
  void dispose() {
    _minutes.dispose();
    _city.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        DropdownButton<_Kind>(
          isExpanded: true,
          value: _kind,
          onChanged: (kind) => _change(() => _kind = kind ?? _kind),
          items: [
            for (final kind in _Kind.values)
              DropdownMenuItem(value: kind, child: Text(kind.label)),
          ],
        ),
        if (_kind == _Kind.timer)
          TextField(
            controller: _minutes,
            keyboardType: TextInputType.number,
            onChanged: (_) => _change(() {}),
            decoration: InputDecoration(
              labelText: 'Хвилин',
              errorText: value == null ? 'Ціле число від 1 до 1440' : null,
            ),
          ),
        if (_kind == _Kind.weather)
          TextField(
            controller: _city,
            maxLength: 60,
            onChanged: (_) => _change(() {}),
            decoration: InputDecoration(
              labelText: 'Місто',
              helperText: 'Серверу потрібен інтернет',
              errorText: value == null ? 'Напишіть назву міста' : null,
            ),
          ),
        if (_kind == _Kind.photo)
          _buildPhotos()
        else
          _buildColors('Колір', _color, (color) => _color = color),
        _buildColors('Фон', _background, (color) => _background = color),
        const Text('Розмір'),
        DropdownButton<WidgetSize>(
          isExpanded: true,
          value: _size,
          onChanged: (size) => _change(() => _size = size ?? _size),
          items: [
            for (final size in WidgetSize.values)
              DropdownMenuItem(value: size, child: Text(size.label)),
          ],
        ),
        // Саме фото є лише на пристрої, тому показати його тут не можна.
        if (value != null && value is! PhotoWidget)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: WidgetView(widget: value),
            ),
          ),
      ],
    );
  }

  Widget _buildPhotos() {
    final photos = widget.items.where((item) => item.isPhoto).toList();
    final isListed = photos.any((item) => item.id == _fileId);
    if (photos.isEmpty) {
      return Text(
        _fileId == null
            ? 'На пристрої ще немає фото, або він офлайн. '
                  'Додайте фото на самому пристрої.'
            : 'Фото вибрано, але зараз пристрій офлайн або фото прибрали.',
      );
    }
    return DropdownButton<String>(
      isExpanded: true,
      value: isListed ? _fileId : null,
      hint: const Text('Виберіть фото'),
      onChanged: (id) => _change(() => _fileId = id),
      items: [
        for (final photo in photos)
          DropdownMenuItem(value: photo.id, child: Text(photo.name)),
      ],
    );
  }

  Widget _buildColors(String title, int selected, ValueChanged<int> onSelect) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(title),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: name, value: color)
                  in widgetColors.entries)
                IconButton(
                  tooltip: '$title: ${name.toLowerCase()}',
                  isSelected: color == selected,
                  onPressed: () => _change(() => onSelect(color)),
                  icon: Icon(Icons.circle_outlined, color: rgb(color)),
                  selectedIcon: Icon(Icons.check_circle, color: rgb(color)),
                  style: IconButton.styleFrom(
                    // Світла рамка, щоб темні кольори було видно на фоні.
                    side: const BorderSide(color: Color(0x66FFFFFF)),
                  ),
                ),
            ],
          ),
        ],
      );
}

/// Екран пульта: налаштувати віджет і показати його на пристрої.
class WidgetSettingsScreen extends StatefulWidget {
  const WidgetSettingsScreen({
    super.key,
    required this.deviceName,
    required this.items,
  });

  final String deviceName;
  final List<RemoteItem> items;

  @override
  State<WidgetSettingsScreen> createState() => _WidgetSettingsScreenState();
}

class _WidgetSettingsScreenState extends State<WidgetSettingsScreen> {
  ScreenWidget? _widget = ScreenWidget.defaultClock;

  @override
  Widget build(BuildContext context) {
    final value = _widget;
    return Scaffold(
      appBar: AppBar(title: Text('Віджет: ${widget.deviceName}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            WidgetForm(
              initial: ScreenWidget.defaultClock,
              items: widget.items,
              onChanged: (value) => setState(() => _widget = value),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: value == null
                  ? null
                  : () => Navigator.of(context).pop(value),
              child: const Text('Показати'),
            ),
          ],
        ),
      ),
    );
  }
}
