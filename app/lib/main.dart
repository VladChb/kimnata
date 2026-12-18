import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'api_client.dart';
import 'linux_system_controller.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'secret_store.dart';
import 'system_controller.dart';
import 'windows_system_controller.dart';

/// Вибирає реалізацію для поточної ОС. Android команди не виконує.
SystemController? createSystemController() {
  if (Platform.isWindows) return WindowsSystemController();
  if (Platform.isLinux) return LinuxSystemController();
  return null;
}

void main() {
  // Потрібно, бо сховище використовуємо ще до показу першого екрана.
  WidgetsFlutterBinding.ensureInitialized();
  final account = Account(api: ApiClient(), store: SystemSecretStore())..load();
  runApp(
    KimnataApp(account: account, systemController: createSystemController()),
  );
}

class KimnataApp extends StatelessWidget {
  const KimnataApp({super.key, required this.account, this.systemController});

  final Account account;
  final SystemController? systemController;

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
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
      ),
      // Екран залежить від того, чи увійшов власник.
      home: ListenableBuilder(
        listenable: account,
        builder: (context, _) {
          final session = account.session;
          if (account.isLoading) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (session == null) return LoginScreen(account: account);
          return HomeScreen(
            session: session,
            onLogout: account.logout,
            systemController: systemController,
          );
        },
      ),
    );
  }
}
