import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/last_seen_text.dart';

void main() {
  final now = DateTime(2026, 12, 18, 16, 30);

  test('час останнього зв\'язку показується зрозуміло', () {
    expect(lastSeenText(null, now), 'офлайн, ще не підключався');
    expect(
      lastSeenText(DateTime(2026, 12, 18, 9, 5), now),
      'офлайн, був на зв\'язку о 09:05',
    );
    expect(
      lastSeenText(DateTime(2026, 12, 17, 23, 59), now),
      'офлайн, був на зв\'язку 17.12.2026 о 23:59',
    );
  });

  test('час UTC із сервера перетворюється на місцевий', () {
    final local = DateTime(2026, 12, 18, 14, 7);
    expect(lastSeenText(local.toUtc(), now), contains('14:07'));
  });
}
