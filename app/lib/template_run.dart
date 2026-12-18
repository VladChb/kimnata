import 'error_text.dart';
import 'template.dart';

/// Стан дії під час запуску. Назви збігаються з протоколом.
enum RunStepState { pending, delay, waiting, running, done, failed, skipped }

enum RunState { running, finished, stopped, cancelled, interrupted }

/// Дія запуску разом із її результатом.
class RunStep {
  const RunStep({
    required this.action,
    required this.deviceName,
    required this.state,
    this.error,
  });

  final TemplateAction action;
  final String deviceName;
  final RunStepState state;

  /// Код помилки або null.
  final String? error;

  static RunStep? tryParse(Object? json) {
    if (json case {
      'deviceName': final String deviceName,
      'state': final String stateCode,
    }) {
      final action = TemplateAction.tryParse(json);
      final state = RunStepState.values.asNameMap()[stateCode];
      if (action == null || state == null) return null;
      return RunStep(
        action: action,
        deviceName: deviceName,
        state: state,
        error: switch (json['error']) {
          final String code => code,
          _ => null,
        },
      );
    }
    return null;
  }

  String get stateText => switch (state) {
    RunStepState.pending => 'чекає черги',
    RunStepState.delay => 'пауза ${action.delaySeconds} с',
    RunStepState.waiting => 'чекає, доки ПК увімкнеться',
    RunStepState.running => 'виконується',
    RunStepState.done => 'виконано',
    RunStepState.failed => 'помилка: ${errorText(error ?? '')}',
    RunStepState.skipped when error != null =>
      'пропущено: ${errorText(error!)}',
    RunStepState.skipped => 'пропущено',
  };
}

/// Один запуск шаблону: той, що триває, або запис журналу.
class TemplateRun {
  const TemplateRun({
    required this.id,
    required this.templateId,
    required this.state,
    required this.startedAt,
    required this.steps,
    required this.isScheduled,
  });

  final String id;
  final String templateId;
  final RunState state;
  final DateTime startedAt;
  final List<RunStep> steps;

  /// true, якщо запустив розклад, а не людина.
  final bool isScheduled;

  bool get isRunning => state == RunState.running;

  static TemplateRun? tryParse(Object? json) {
    if (json case {
      'id': final String id,
      'templateId': final String templateId,
      'state': final String stateCode,
      'startedAt': final String startedAtText,
      'steps': final List<Object?> items,
    }) {
      final state = RunState.values.asNameMap()[stateCode];
      final startedAt = DateTime.tryParse(startedAtText);
      final steps = [for (final item in items) ?RunStep.tryParse(item)];
      if (state == null || startedAt == null) return null;
      if (steps.length != items.length) return null;
      return TemplateRun(
        id: id,
        templateId: templateId,
        state: state,
        startedAt: startedAt,
        steps: steps,
        isScheduled: json['scheduled'] == true,
      );
    }
    return null;
  }

  String get stateText {
    final done = steps.where((step) => step.state == RunStepState.done).length;
    return switch (state) {
      RunState.running => 'Виконується',
      RunState.finished when done == steps.length => 'Виконано',
      RunState.finished => 'Виконано $done з ${steps.length}',
      RunState.stopped => 'Зупинено',
      RunState.cancelled => 'Скасовано: ПК не підключений',
      RunState.interrupted => 'Перервано: сервер зупинився',
    };
  }
}
