import 'device_action.dart';
import 'room_connection.dart';
import 'screen_widget.dart';
import 'template.dart';

/// Готові приклади: усі вигляди кімнати, крім звичайного.
final exampleScenes = [
  ...RoomScene.values.where((scene) => scene != RoomScene.day),
];

/// Створює приклад для пристроїв власника. Його ще не збережено:
/// людина бачить дії в редакторі й може їх змінити.
Template exampleTemplate(RoomScene scene, List<RemotePc> devices) {
  // Дії ПК ідуть на перший ПК, а віджети на перший телефон чи планшет.
  final pc = devices.where((device) => !device.isScreenOnly).firstOrNull;
  final screen = devices.where((device) => device.isScreenOnly).firstOrNull;

  List<TemplateAction> actions(
    RemotePc? device,
    List<(int delaySeconds, DeviceAction action)> items,
  ) => [
    // Немає такого пристрою — немає і його дій.
    if (device != null)
      for (final (delaySeconds, action) in items)
        TemplateAction(
          deviceId: device.deviceId,
          delaySeconds: delaySeconds,
          action: action,
        ),
  ];

  return Template(
    name: scene.label,
    offlinePolicy: OfflinePolicy.skip,
    scene: scene,
    actions: switch (scene) {
      RoomScene.day => const [],
      RoomScene.defence => [
        ...actions(pc, [(0, const MuteAction(true))]),
        ...actions(screen, [(0, _timer(10))]),
      ],
      RoomScene.cinema => [
        ...actions(pc, [
          (0, const MuteAction(false)),
          (0, const VolumeAction(70)),
        ]),
        ...actions(screen, [(0, _darkClock)]),
      ],
      RoomScene.study => [
        ...actions(pc, [(0, const VolumeAction(20))]),
        ...actions(screen ?? pc, [(0, _timer(25))]),
      ],
      RoomScene.night => [
        ...actions(screen, [(0, _darkClock)]),
        ...actions(pc, [
          (0, const MuteAction(true)),
          // Пауза дає час натиснути «Зупинити».
          (10, const PowerAction(PowerCommand.sleep)),
        ]),
      ],
    },
  );
}

ShowWidgetAction _timer(int minutes) => ShowWidgetAction(
  TimerWidget(
    seconds: minutes * 60,
    color: 0xFFC04D,
    background: 0x2B1D45,
    size: WidgetSize.large,
  ),
);

const _darkClock = ShowWidgetAction(
  ClockWidget(color: 0xCFC4E8, background: 0x000000, size: WidgetSize.medium),
);
