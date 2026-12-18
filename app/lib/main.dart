import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'android_system_controller.dart';
import 'api_client.dart';
import 'device_pairing.dart';
import 'launch_items.dart';
import 'linux_system_controller.dart';
import 'room_connection.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/this_pc_screen.dart';
import 'secret_store.dart';
import 'system_controller.dart';
import 'windows_system_controller.dart';

/// Вибирає реалізацію для поточної ОС. Android лише показує віджети.
SystemController? createSystemController() {
  if (Platform.isWindows) return WindowsSystemController();
  if (Platform.isLinux) return LinuxSystemController();
  if (Platform.isAndroid) return AndroidSystemController();
  return null;
}

void main() {
  // Потрібно, бо сховище використовуємо ще до показу першого екрана.
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient();
  final store = SystemSecretStore();
  runApp(
    KimnataApp(
      api: api,
      account: Account(api: api, store: store)..load(),
      pairing: DevicePairing(api: api, store: store)..load(),
      launchItems: LaunchItems(store)..load(),
      systemController: createSystemController(),
    ),
  );
}

class KimnataApp extends StatelessWidget {
  const KimnataApp({
    super.key,
    required this.api,
    required this.account,
    required this.pairing,
    required this.launchItems,
    this.systemController,
    this.connect = connectRemote,
  });

  final ApiClient api;
  final Account account;
  final DevicePairing pairing;
  final LaunchItems launchItems;
  final SystemController? systemController;

  /// У тестах замінює справжнє з'єднання пульта.
  final RoomConnection Function(Session session) connect;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Кімната',
      // Стрічка DEBUG закривала б код кімнати на великому екрані.
      debugShowCheckedModeBanner: false,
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
      home: StartScreen(
        api: api,
        account: account,
        pairing: pairing,
        launchItems: launchItems,
        systemController: systemController,
        connect: connect,
      ),
    );
  }
}

/// Вибирає перший екран: «Цей ПК», вхід або головний.
class StartScreen extends StatefulWidget {
  const StartScreen({
    super.key,
    required this.api,
    required this.account,
    required this.pairing,
    required this.launchItems,
    this.systemController,
    this.connect = connectRemote,
  });

  final ApiClient api;
  final Account account;
  final DevicePairing pairing;
  final LaunchItems launchItems;
  final SystemController? systemController;

  /// У тестах замінює справжнє з'єднання пульта.
  final RoomConnection Function(Session session) connect;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  /// null, доки не завершилося завантаження збережених даних.
  bool? _showThisPc;

  @override
  Widget build(BuildContext context) {
    final StartScreen(:account, :pairing, :systemController) = widget;
    return ListenableBuilder(
      listenable: Listenable.merge([account, pairing]),
      builder: (context, _) {
        if (account.isLoading || pairing.isLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        // Підключений ПК після запуску одразу чекає на команди. Телефон
        // власника частіше потрібен як пульт, тому відкриває меню.
        // ??= присвоює значення лише один раз, як у C#.
        final showThisPc = _showThisPc ??=
            pairing.device != null &&
            !(Platform.isAndroid && account.session != null);
        if (systemController != null && showThisPc) {
          return ThisPcScreen(
            pairing: pairing,
            systemController: systemController,
            launchItems: widget.launchItems,
            lastServerUrl: account.lastServerUrl,
            onClose: () => setState(() => _showThisPc = false),
          );
        }
        final onOpenThisPc = systemController == null
            ? null
            : () => setState(() => _showThisPc = true);
        final session = account.session;
        if (session == null) {
          return LoginScreen(account: account, onOpenThisPc: onOpenThisPc);
        }
        return HomeScreen(
          api: widget.api,
          session: session,
          onLogout: account.logout,
          onOpenThisPc: onOpenThisPc,
          connect: widget.connect,
        );
      },
    );
  }
}
