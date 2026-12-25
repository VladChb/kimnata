import 'package:material_ui/material_ui.dart';

/// Варіант відповіді та частка тих, хто його вибрав.
class OptionResultRow extends StatelessWidget {
  const OptionResultRow({
    super.key,
    required this.text,
    required this.count,
    required this.total,
    this.isCorrect = false,
  });

  final String text;
  final int count;
  final int total;
  final bool isCorrect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        spacing: 6,
        children: [
          Row(
            spacing: 12,
            children: [
              if (isCorrect)
                const Icon(
                  Icons.check_circle,
                  semanticLabel: 'Правильна відповідь',
                ),
              Expanded(child: Text(text)),
              Text('$count'),
            ],
          ),
          LinearProgressIndicator(
            value: total == 0 ? 0 : count / total,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}
