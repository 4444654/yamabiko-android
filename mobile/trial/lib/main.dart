// Yamabiko Android client — application entry point.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'glass.dart';
import 'pages/nodes_page.dart';
import 'pages/run_page.dart';
import 'pages/settings_page.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Start from the last session's preferences so the first frame already has
  // the right palette and theme (AppState.load() runs before the UI appears).
  final sp = await SharedPreferences.getInstance();
  AppState.instance.themeMode = sp.getString('theme') ?? 'auto';
  AppState.instance.palette = sp.getString('palette') ?? 'yamabiko';
  runApp(const YamabikoApp());
  AppState.instance.load();
}

class YamabikoApp extends StatelessWidget {
  const YamabikoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        YamabikoColors.usePalette(s.palette);
        final mode = switch (s.themeMode) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
        return MaterialApp(
          title: 'Yamabiko',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: mode,
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const MainShell(),
        );
      },
    );
  }
}

ThemeData _theme(Brightness b) {
  final dark = b == Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    colorSchemeSeed: YamabikoColors.green,
    brightness: b,
    scaffoldBackgroundColor: dark
        ? YamabikoColors.fieldDark
        : YamabikoColors.field,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(elevation: 0, scrolledUnderElevation: 0),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: GlassBackdrop(
        child: IndexedStack(
          index: _index,
          children: const [RunPage(), NodesPage(), SettingsPage()],
        ),
      ),
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: dark
                      ? const Color(0x1FFFFFFF)
                      : const Color(0x12000000),
                  width: 0.5,
                ),
              ),
            ),
            child: NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              height: 62,
              elevation: 0,
              backgroundColor: dark
                  ? const Color(0x991A1D24)
                  : const Color(0x99FFFFFF),
              indicatorColor: YamabikoColors.greenSoft,
              surfaceTintColor: Colors.transparent,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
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
          ),
        ),
      ),
    );
  }
}
