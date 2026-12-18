/// Текст статусу пристрою, який зараз не підключений.
///
/// [now] передаємо ззовні, щоб у тестах час був сталим.
String lastSeenText(DateTime? lastSeenAt, DateTime now) {
  if (lastSeenAt == null) return 'офлайн, ще не підключався';
  // Сервер надсилає час UTC, а людині потрібен місцевий.
  final time = lastSeenAt.toLocal();
  final today = now.toLocal();
  final clock = '${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';
  final isToday =
      time.year == today.year &&
      time.month == today.month &&
      time.day == today.day;
  if (isToday) return 'офлайн, був на зв\'язку о $clock';
  final date = '${_twoDigits(time.day)}.${_twoDigits(time.month)}.${time.year}';
  return 'офлайн, був на зв\'язку $date о $clock';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// Дата й час запуску шаблону, наприклад «18.12 19:40».
String dateTimeText(DateTime time) {
  final local = time.toLocal();
  return '${_twoDigits(local.day)}.${_twoDigits(local.month)} '
      '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
}
