// Yamabiko Android client — entry point and navigation shell.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_state.dart';
import 'pages/nodes_page.dart';
import 'pages/run_page.dart';
import 'pages/settings_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const YamabikoApp());
}

/// The palette the run page is drawn in, lifted from the iOS client: a cool
/// lavender-grey field, white cards, a single green for "running", red for the
/// disconnect affordance.
class YamabikoColors {
  static const Color field = Color(0xFFF1F1F6);
  static const Color fieldDark = Color(0xFF0E1015);
  static const Color card = Colors.white;
  static const Color cardDark = Color(0xFF1A1D24);
  static const Color green = Color(0xFF2E7D32);
  static const Color greenSoft = Color(0xFFDFF0DF);
  static const Color orange = Color(0xFFE8A33D);
  static const Color orangeSoft = Color(0xFFFDEBD3);
  static const Color red = Color(0xFFE53935);
  static const Color redSoft = Color(0xFFFAD4D4);
  static const Color greyText = Color(0xFF8E8E93);
  static const Color tile = Color(0xFFECECF0);
  static const Color tileDark = Color(0xFF262A33);
}

class YamabikoApp extends StatefulWidget {
  const YamabikoApp({super.key});

  @override
  State<YamabikoApp> createState() => _YamabikoAppState();
}

class _YamabikoAppState extends State<YamabikoApp> {
  @override
  void initState() {
    super.initState();
    AppState.instance.load();
  }

  ThemeData _theme(Brightness b) => ThemeData(
    colorSchemeSeed: YamabikoColors.green,
    brightness: b,
    useMaterial3: true,
    scaffoldBackgroundColor:
        b == Brightness.light ? YamabikoColors.field : YamabikoColors.fieldDark,
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) => MaterialApp(
        title: 'Yamabiko',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode:
            AppState.instance.darkMode ? ThemeMode.dark : ThemeMode.light,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('zh'), Locale('en')],
        locale: const Locale('zh'),
        home: const MainShell(),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [RunPage(), NodesPage(), SettingsPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        height: 64,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.speed_outlined),
            selectedIcon: Icon(Icons.speed),
            label: '运行',
          ),
          NavigationDestination(
            icon: Icon(Icons.hub_outlined),
            selectedIcon: Icon(Icons.hub),
            label: '节点',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}