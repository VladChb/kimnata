import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'home_screen.dart';
import 'linux_system_controller.dart';
import 'system_controller.dart';
import 'windows_system_controller.dart';

/// Вибирає реалізацію для поточної ОС. Android команди не виконує.
SystemController? createSystemController() {
  if (Platform.isWindows) return WindowsSystemController();
  if (Platform.isLinux) return LinuxSystemController();
  return null;
}

void main() {
  runApp(const KimnataApp());
}

class KimnataApp extends StatelessWidget {
  const KimnataApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Кімната',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4A2F6E),
          brightness: Brightness.dark,
          surface: const Color(0xFF2B1D45),
          primary: const Color(0xFFFFC58F),
          onPrimary: const Color(0xFF1B1030),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
        ),
      ),
      home: HomeScreen(systemController: createSystemController()),
    );
  }
}
