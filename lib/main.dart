import 'package:flutter/material.dart';
import 'api_client.dart';
import 'screens/home_shell.dart';
import 'screens/setup_screen.dart';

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

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _client,
      builder: (context, _) {
        final lightTheme = ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2563EB),
            brightness: Brightness.light,
          ),
          scaffoldBackgroundColor: const Color(0xFFF4F7FB),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.white,
            foregroundColor: Color(0xFF0F172A),
            elevation: 0,
            scrolledUnderElevation: 1,
          ),
        );

        final darkTheme = ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF3B82F6),
            brightness: Brightness.dark,
          ),
          scaffoldBackgroundColor: const Color(0xFF0B111E),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF111C2D),
            foregroundColor: Color(0xFFF8FAFC),
            elevation: 0,
            scrolledUnderElevation: 1,
          ),
        );

        return MaterialApp(
          title: 'MuseBox',
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: _client.isDark ? ThemeMode.dark : ThemeMode.light,
          home: !_ready
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : (_client.isConfigured
                  ? HomeShell(client: _client)
                  : SetupScreen(client: _client)),
        );
      },
    );
  }
}
