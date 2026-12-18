import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';

void main() {
  test('дозволені дії розпізнаються', () {
    for (final json in [
      {'type': 'open_url', 'url': 'https://example.com'},
      {'type': 'slides', 'direction': 'next'},
      {'type': 'slides', 'direction': 'previous'},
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
      {'type': 'slides', 'direction': 'up'},
      {'type': 'slides', 'direction': 'next', 'extra': 1},
    ]) {
      expect(DeviceAction.tryParse(json), isNull, reason: '$json');
    }
  });
}
