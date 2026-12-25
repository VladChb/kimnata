import 'dart:convert';
import 'dart:typed_data';

import 'device_action.dart';
import 'room_connection.dart';
import 'template.dart';

/// Шаблон, прочитаний із файлу. Пристрої в ньому мають лише назви:
/// номери з чужого облікового запису тут нічого не означають.
class TemplateFile {
  const TemplateFile._({
    required this.name,
    required this.offlinePolicy,
    required this.scene,
    required this.deviceNames,
    required this.actions,
  });

  static const maxBytes = 200000;
  static const _format = 'kimnata-template';

  final String name;
  final OfflinePolicy offlinePolicy;
  final RoomScene scene;
  final List<String> deviceNames;

  /// [device] — номер у [deviceNames].
  final List<({int device, int delaySeconds, DeviceAction action})> actions;

  /// Записує шаблон у JSON. Розклад не входить: інша людина
  /// має сама вирішити, коли запускати дії на своїх пристроях.
  static Uint8List encode(Template template, List<RemotePc> pcs) {
    final ids = {for (final item in template.actions) item.deviceId}.toList();
    final json = {
      'format': _format,
      'version': 1,
      'name': template.name,
      'offlinePolicy': template.offlinePolicy.name,
      'scene': template.scene.name,
      'devices': [
        for (final id in ids)
          pcs.where((pc) => pc.deviceId == id).firstOrNull?.name ?? 'Пристрій',
      ],
      'actions': [
        for (final item in template.actions)
          {
            'device': ids.indexOf(item.deviceId),
            'delaySeconds': item.delaySeconds,
            'action': item.action.toJson(),
          },
      ],
    };
    return utf8.encode(const JsonEncoder.withIndent('  ').convert(json));
  }

  /// Файл міг змінити хто завгодно, тому перевіряємо кожне поле.
  /// Повертає null, якщо це не шаблон. Сервер перевірить його ще раз.
  static TemplateFile? tryParse(Uint8List bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
    if (json case {
      'format': _format,
      'version': 1,
      'name': final String name,
      'offlinePolicy': final String policyName,
      'scene': final String sceneName,
      'devices': final List<Object?> devices,
      'actions': final List<Object?> items,
    }) {
      final policy = OfflinePolicy.values.asNameMap()[policyName];
      final scene = RoomScene.values.asNameMap()[sceneName];
      final deviceNames = devices.whereType<String>().toList();
      final actions = [
        for (final item in items)
          if (item
              case {
                'device': final int device,
                'delaySeconds': final int delaySeconds,
                'action': final Object? actionJson,
              }
              when device >= 0 &&
                  device < devices.length &&
                  delaySeconds >= 0 &&
                  delaySeconds <= TemplateAction.maxDelaySeconds)
            if (DeviceAction.tryParse(actionJson) case final action?)
              (device: device, delaySeconds: delaySeconds, action: action),
      ];
      // Пропущена дія зникла б без попередження, тому відхиляємо весь файл.
      final isValid =
          policy != null &&
          scene != null &&
          deviceNames.length == devices.length &&
          actions.length == items.length &&
          actions.isNotEmpty &&
          actions.length <= Template.maxActions;
      if (!isValid) return null;
      return TemplateFile._(
        name: name,
        offlinePolicy: policy,
        scene: scene,
        deviceNames: deviceNames,
        actions: actions,
      );
    }
    return null;
  }

  /// Замінює пристрої з файлу вашими. [deviceIds] у порядку [deviceNames].
  Template toTemplate(List<String> deviceIds) => Template(
    name: name,
    offlinePolicy: offlinePolicy,
    scene: scene,
    actions: [
      for (final (:device, :delaySeconds, :action) in actions)
        TemplateAction(
          deviceId: deviceIds[device],
          delaySeconds: delaySeconds,
          action: action,
        ),
    ],
  );
}

/// Назва файлу без символів, які забороняє Windows.
String templateFileName(String name) =>
    '${name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')}.json';
