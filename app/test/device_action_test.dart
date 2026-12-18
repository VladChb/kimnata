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
      {'type': 'media', 'command': 'next', 'extra': 1},
      {'type': 'slides', 'command': 'next', 'extra': 1},
    ]) {
      expect(DeviceAction.tryParse(json), isNull, reason: '$json');
    }
  });
}
