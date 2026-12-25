import 'package:material_ui/material_ui.dart';

import '../template.dart';

const _months = [
  'Січень',
  'Лютий',
  'Березень',
  'Квітень',
  'Травень',
  'Червень',
  'Липень',
  'Серпень',
  'Вересень',
  'Жовтень',
  'Листопад',
  'Грудень',
];

/// Тижні місяця з понеділка. null — клітинка іншого місяця.
List<List<int?>> monthWeeks(int year, int month) {
  final skipped = DateTime(year, month).weekday - 1;
  // Нульовий день наступного місяця — це останній день поточного.
  final days = DateTime(year, month + 1, 0).day;
  final cells = [
    for (var i = 0; i < skipped; i++) null,
    for (var day = 1; day <= days; day++) day,
  ];
  while (cells.length % 7 != 0) {
    cells.add(null);
  }
  return [for (var i = 0; i < cells.length; i += 7) cells.sublist(i, i + 7)];
}

/// Вміст віджета «Календар»: місяць і сьогоднішній день.
class CalendarView extends StatelessWidget {
  const CalendarView({
    super.key,
    required this.today,
    required this.color,
    required this.background,
  });

  final DateTime today;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => FittedBox(
    child: DefaultTextStyle.merge(
      style: TextStyle(color: color, fontSize: 24),
      child: Column(
        spacing: 6,
        children: [
          Text(
            '${_months[today.month - 1]} ${today.year}',
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w600),
          ),
          Row(
            children: [
              for (final name in TemplateSchedule.dayNames)
                _cell(
                  Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          for (final week in monthWeeks(today.year, today.month))
            Row(
              children: [
                for (final day in week)
                  _cell(
                    day == today.day
                        ? _buildToday('$day')
                        : Text(day == null ? '' : '$day'),
                  ),
              ],
            ),
        ],
      ),
    ),
  );

  Widget _cell(Widget child) =>
      SizedBox(width: 62, height: 46, child: Center(child: child));

  Widget _buildToday(String day) => Semantics(
    label: 'Сьогодні',
    child: Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Text(
        day,
        style: TextStyle(color: background, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
