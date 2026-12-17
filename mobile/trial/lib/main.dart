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

/// One of the six accent palettes the iOS client offers, named after the
/// Shinkansen services (Yamabiko first).
class YamabikoPalette {
  final String id;
  final String name;
  final String kana;
  final Color accent;
  final Color accentSoft;
  const YamabikoPalette(
    this.id,
    this.name,
    this.kana,
    this.accent,
    this.accentSoft,
  );
}

const List<YamabikoPalette> yamabikoPalettes = [
  YamabikoPalette(
    'yamabiko',
    'Yamabiko',
    'やまびこ',
    Color(0xFF2E7D32),
    Color(0xFFDFF0DF),
  ),
  YamabikoPalette(
    'tsubasa',
    'Tsubasa',
    'つばさ',
    Color(0xFF7B4FBF),
    Color(0xFFE9E0F6),
  ),
  YamabikoPalette(
    'hayabusa',
    'Hayabusa',
    'はやぶさ',
    Color(0xFF00897B),
    Color(0xFFD5EFEA),
  ),
  YamabikoPalette(
    'komachi',
    'Komachi',
    'こまち',
    Color(0xFFB23A3A),
    Color(0xFFF7DEDE),
  ),
  YamabikoPalette(
    'kagayaki',
    'Kagayaki',
    'かがやき',
    Color(0xFF2F6FD0),
    Color(0xFFDCE7F9),
  ),
  YamabikoPalette('toki', 'Toki', 'とき', Color(0xFFD8698F), Color(0xFFF9E1EA)),
];

/// The palette the run page is drawn in, lifted from the iOS client: a cool
/// lavender-grey field, white cards, one accent for "running" (the chosen
/// palette), red for the disconnect affordance.
class YamabikoColors {
  static YamabikoPalette _palette = yamabikoPalettes[0];

  /// Switch the accent colours; call when the settings change.
  static void usePalette(String id) {
    for (final p in yamabikoPalettes) {
      if (p.id == id) {
        _palette = p;
        return;
      }
    }
    _palette = yamabikoPalettes[0];
  }

  static YamabikoPalette get palette => _palette;
  static Color get green => _palette.accent;
  static Color get greenSoft => _palette.accentSoft;
  static const Color field = Color(0xFFF1F1F6);
  static const Color fieldDark = Color(0xFF0E1015);
  static const Color card = Colors.white;
  static const Color cardDark = Color(0xFF1A1D24);
  static const Color orange = Color(0xFFE8A33D);
  static const Color orangeSoft = Color(0xFFFDEBD3);
  static const Color red = Color(0xFFE53935);
  static const Color redSoft = Color(0xFFFAD4D4);
  static const Color greyText = Color(0xFF8E8E93);
  static const Color tile = Color(0xFFECECF0);
  static const Color tileDark = Color(0xFF262A33);
}

/// The app's own release, shown at the foot of the settings page.
const String kAppVersion = '0.3.2';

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
    scaffoldBackgroundColor: b == Brightness.light
        ? YamabikoColors.field
        : YamabikoColors.fieldDark,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        YamabikoColors.usePalette(AppState.instance.palette);
        return MaterialApp(
          title: 'Yamabiko',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: switch (AppState.instance.themeMode) {
            'dark' => ThemeMode.dark,
            'light' => ThemeMode.light,
            _ => ThemeMode.system,
          },
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('zh'), Locale('en')],
          locale: const Locale('zh'),
          home: const MainShell(),
        );
      },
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
