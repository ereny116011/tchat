import 'package:flutter/material.dart';

import 'api.dart';
import 'settings.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TChatApp());
}

class TChatApp extends StatefulWidget {
  const TChatApp({super.key});

  @override
  State<TChatApp> createState() => _TChatAppState();
}

class _TChatAppState extends State<TChatApp> {
  bool _loading = true;
  bool _loggedIn = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    await AppSettings.instance.load();
    await Api.loadToken();
    if (Api.token != null) {
      try {
        final profile = await Api.profile();
        Api.username = profile['username']?.toString() ?? Api.username;
        _loggedIn = true;
      } catch (_) {
        await Api.clearToken();
        _loggedIn = false;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppSettings.instance.seedColor,
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) => MaterialApp(
      title: 'TChat',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: AppSettings.instance.themeMode,
      home: _loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _loggedIn
              ? HomeScreen(
                  onLoggedOut: () => setState(() => _loggedIn = false),
                  onToggleTheme: () {
                    final settings = AppSettings.instance;
                    settings.themeMode =
                        settings.themeMode == ThemeMode.dark
                            ? ThemeMode.light
                            : ThemeMode.dark;
                    settings.save();
                  },
                )
              : AuthScreen(
                  onLoggedIn: () => setState(() => _loggedIn = true),
                ),
      ),
    );
  }
}
