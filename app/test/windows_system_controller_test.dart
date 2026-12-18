import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/device_action.dart';
import 'package:kimnata/system_controller.dart';
import 'package:kimnata/windows_system_controller.dart';

void main() {
  test('зниклий файл дає помилку, а не вікно Windows', () async {
    await expectLater(
      WindowsSystemController().launch(LaunchKind.file, r'C:\немає\a.pptx'),
      throwsA(
        isA<SystemActionException>().having(
          (exception) => exception.message,
          'message',
          'launch_failed',
        ),
      ),
    );
  }, skip: !Platform.isWindows);
}
