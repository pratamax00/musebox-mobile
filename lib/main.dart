import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_client.dart';
import 'screens/home_shell.dart';
import 'screens/setup_screen.dart';
import 'widgets/musebox_logo.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MuseBoxApp());
}

class MuseBoxApp extends StatefulWidget {
  const MuseBoxApp({super.key});

  @override
  State<MuseBoxApp> createState() => _MuseBoxAppState();
}

class _MuseBoxAppState extends State<MuseBoxApp> with WidgetsBindingObserver {
  final MuseBoxClient _client = MuseBoxClient();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    await _client.loadSavedConfig();
    if (_client.isConfigured) {
      await _client.refreshAll();
      _client.connectWs();
    }
    if (mounted) setState(() => _ready = true);
    // Silent background update check on launch
    _client.checkLatestRelease(silent: true).catchError(
          (_) => const ReleaseUpdateInfo(
            latestTag: 'v${MuseBoxClient.appVersion}',
            htmlUrl: '',
            apkDownloadUrl: null,
            hasUpdate: false,
          ),
        );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _client.isConfigured) {
      _client.connectWs();
      _client.refreshAll();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _client.dispose();
    super.dispose();
  }

  /// Soft OLED Monochrome palette: zero harsh pure-white glare on AMOLED.
  ThemeData _buildOledDarkTheme() {
    const oledBg = Color(0xFF000000);
    const carbon = Color(0xFF121215);
    const border = Color(0xFF232328);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: oledBg,
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFD4D4D8), // Soft zinc-white (comfortable on OLED)
        onPrimary: Color(0xFF09090B),
        secondary: Color(0xFF22C55E),
        onSecondary: Color(0xFF000000),
        surface: carbon,
        onSurface: Color(0xFFE4E4E7),
        surfaceContainerHighest: Color(0xFF1C1C20),
        outlineVariant: border,
        error: Color(0xFFEF4444),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: oledBg,
        foregroundColor: Color(0xFFE4E4E7),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      cardTheme: CardThemeData(
        color: carbon,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: border),
        ),
      ),
      dividerColor: border,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF1F1F24),
        contentTextStyle: const TextStyle(color: Color(0xFFE4E4E7)),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  ThemeData _buildCleanLightTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF18181B),
        onPrimary: Color(0xFFFFFFFF),
        secondary: Color(0xFF16A34A),
        onSecondary: Color(0xFFFFFFFF),
        surface: Color(0xFFFFFFFF),
        onSurface: Color(0xFF0F172A),
        surfaceContainerHighest: Color(0xFFF1F5F9),
        outlineVariant: Color(0xFFE2E8F0),
        error: Color(0xFFDC2626),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFFFFFFF),
        foregroundColor: Color(0xFF0F172A),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      dividerColor: const Color(0xFFE2E8F0),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _client,
      builder: (context, _) {
        return MaterialApp(
          title: 'MuseBox',
          debugShowCheckedModeBanner: false,
          theme: _buildCleanLightTheme(),
          darkTheme: _buildOledDarkTheme(),
          themeMode: _client.isDark ? ThemeMode.dark : ThemeMode.light,
          home: !_ready
              ? const _SplashScreen()
              : (_client.isConfigured
                  ? HomeShell(client: _client)
                  : SetupScreen(client: _client)),
        );
      },
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              const MuseBoxLogo(size: 72, borderRadius: 20),
              const SizedBox(height: 20),
              const Text(
                'MUSEBOX',
                style: TextStyle(
                  color: Color(0xFFE4E4E7),
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Command hub multi-agen ringan',
                style: TextStyle(color: Color(0xFF71717A), fontSize: 12.5),
              ),
              const Spacer(),
              SizedBox(
                width: 180,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: const LinearProgressIndicator(
                    minHeight: 3,
                    backgroundColor: Color(0xFF1C1C20),
                    color: Color(0xFFD4D4D8),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Menyambungkan ke server...',
                style: TextStyle(color: Color(0xFF71717A), fontSize: 11.5),
              ),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }
}
