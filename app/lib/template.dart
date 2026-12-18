import 'device_action.dart';

/// Що робити, якщо пристрій офлайн. Назви збігаються з протоколом.
enum OfflinePolicy {
  skip('Пропустити його дії'),
  wait('Зачекати на нього'),
  cancel('Скасувати запуск');

  const OfflinePolicy(this.label);

  final String label;
}

/// Дія шаблону. Це клас, а не record: список для перетягування
/// розрізняє рядки за об'єктами, а дві дії можуть мати однаковий вміст.
class TemplateAction {
  TemplateAction({
    required this.deviceId,
    required this.delaySeconds,
    required this.action,
  });

  static const maxDelaySeconds = 3600;

  final String deviceId;

  /// Пауза перед дією.
  final int delaySeconds;
  final DeviceAction action;

  static TemplateAction? tryParse(Object? json) {
    if (json case {
      'deviceId': final String deviceId,
      'delaySeconds': final int delaySeconds,
      'action': final Object actionJson,
    }) {
      final action = DeviceAction.tryParse(actionJson);
      if (action == null) return null;
      return TemplateAction(
        deviceId: deviceId,
        delaySeconds: delaySeconds,
        action: action,
      );
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'deviceId': deviceId,
    'delaySeconds': delaySeconds,
    'action': action.toJson(),
  };
}

class Template {
  const Template({
    this.id,
    required this.name,
    required this.offlinePolicy,
    required this.actions,
  });

  static const maxActions = 50;

  /// null, доки сервер не зберіг шаблон.
  final String? id;
  final String name;
  final OfflinePolicy offlinePolicy;
  final List<TemplateAction> actions;

  /// Чи є в шаблоні сон або вимкнення: запуск тоді треба підтвердити.
  bool get stopsPc => actions.any(
    (item) => switch (item.action) {
      PowerAction(:final command) => command.stopsPc,
      _ => false,
    },
  );

  /// Повертає null, якщо хоч щось не розпізнано. Інакше невідома дія
  /// зникла б без попередження після наступного збереження.
  static Template? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'offlinePolicy': final String policyCode,
      'actions': final List<Object?> items,
    }) {
      final policy = OfflinePolicy.values.asNameMap()[policyCode];
      final actions = [
        for (final item in items) ?TemplateAction.tryParse(item),
      ];
      if (policy == null || actions.length != items.length) return null;
      return Template(
        id: id,
        name: name,
        offlinePolicy: policy,
        actions: actions,
      );
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'name': name,
    'offlinePolicy': offlinePolicy.name,
    'actions': [for (final action in actions) action.toJson()],
  };
}
