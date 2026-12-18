import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';

void main() {
  test('дозволені дії розпізнаються', () {
    for (final json in [
      {'type': 'open_url', 'url': 'https://example.com'},
      {'type': 'slides', 'command': 'next'},
      {'type': 'slides', 'command': 'previous'},
      {'type': 'slides', 'command': 'black'},
      {'type': 'media', 'command': 'play_pause'},
      {'type': 'media', 'command': 'next'},
      {'type': 'media', 'command': 'previous'},
      {'type': 'set_volume', 'level': 0},
      {'type': 'set_volume', 'level': 100},
      {'type': 'mute', 'muted': true},
      {'type': 'power', 'command': 'lock'},
      {'type': 'power', 'command': 'sleep'},
      {'type': 'power', 'command': 'shutdown'},
      {'type': 'open_app', 'appId': 'a1'},
      {'type': 'open_file', 'fileId': 'f1'},
    ]) {
      expect(DeviceAction.tryParse(json)?.toJson(), json);
    }
  });

  test('недозволені дії відхиляються', () {
    for (final json in [
      null,
      'slides',
      {'type': 'shell', 'command': 'calc'},
      {'type': 'open_url', 'url': 'file:///C:/Windows/System32/calc.exe'},
      {'type': 'open_url', 'url': 'javascript:alert(1)'},
      {'type': 'open_url', 'url': 'calc.exe'},
      {'type': 'open_url', 'url': 5},
      {'type': 'slides', 'command': 'up'},
      {'type': 'media', 'command': 'playPause'},
      {'type': 'media', 'command': 'stop'},
      {'type': 'set_volume', 'level': -1},
      {'type': 'set_volume', 'level': 101},
      {'type': 'set_volume', 'level': 50.5},
      {'type': 'set_volume', 'level': '50'},
      {'type': 'mute', 'muted': 1},
      {'type': 'power', 'command': 'restart'},
      {'type': 'open_app', 'path': 'calc.exe'},
      {'type': 'open_app', 'appId': 'a1', 'path': 'calc.exe'},
      {'type': 'open_file', 'fileId': 5},
      {'type': 'media', 'command': 'next', 'extra': 1},
      {'type': 'slides', 'command': 'next', 'extra': 1},
    ]) {
      expect(DeviceAction.tryParse(json), isNull, reason: '$json');
    }
  });
}
