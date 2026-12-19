// Yamabiko Android client — application entry point.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'design.dart';
import 'glass.dart';
import 'pages/nodes_page.dart';
import 'pages/run_page.dart';
import 'pages/settings_page.dart';
import 'pages/traffic_page.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Start from the last session's preferences so the first frame already has
  // the right palette and theme (AppState.load() runs before the UI appears).
  final sp = await SharedPreferences.getInstance();
  AppState.instance.themeMode = sp.getString('theme') ?? 'auto';
  AppState.instance.palette = sp.getString('palette') ?? 'nozomi';
  await Design.instance.load();
  runApp(const YamabikoApp());
  AppState.instance.load();
}

class YamabikoApp extends StatelessWidget {
  const YamabikoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.instance, Design.instance]),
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
          // 设计参数 → 字号: one textScaler for every text in the app.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(Design.instance.tokens.typeSize),
            ),
            child: child!,
          ),
          home: const MainShell(),
        );
      },
    );
  }
}

ThemeData _theme(Brightness b) {
  final dark = b == Brightness.dark;
  final base = ThemeData(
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
  // Tabular figures: every number in the app lines up column-wise.
  TextStyle? tnum(TextStyle? s) =>
      s?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: tnum(t.displayLarge),
      displayMedium: tnum(t.displayMedium),
      displaySmall: tnum(t.displaySmall),
      headlineLarge: tnum(t.headlineLarge),
      headlineMedium: tnum(t.headlineMedium),
      headlineSmall: tnum(t.headlineSmall),
      titleLarge: tnum(t.titleLarge),
      titleMedium: tnum(t.titleMedium),
      titleSmall: tnum(t.titleSmall),
      bodyLarge: tnum(t.bodyLarge),
      bodyMedium: tnum(t.bodyMedium),
      bodySmall: tnum(t.bodySmall),
      labelLarge: tnum(t.labelLarge),
      labelMedium: tnum(t.labelMedium),
      labelSmall: tnum(t.labelSmall),
    ),
    // The nav bar's selected icon sits on `greenSoft` (a light tint in every
    // palette): the M3 defaults pick a light on-secondary-container colour in
    // the dark theme and the icon vanishes. The accent itself reads on the
    // tint in both themes; unselected icons use the muted grey.
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: YamabikoColors.greenSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? YamabikoColors.green
              : (dark ? YamabikoColors.mutedDark : YamabikoColors.mutedLight),
        ),
      ),
    ),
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
          children: const [
            ContentWidth(child: RunPage()),
            ContentWidth(child: TrafficPage()),
            ContentWidth(child: NodesPage()),
            ContentWidth(child: SettingsPage()),
          ],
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
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: kContentMaxWidth),
                child: NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: (i) {
                    HapticFeedback.selectionClick();
                    setState(() => _index = i);
                  },
                  height: 62,
                  elevation: 0,
                  backgroundColor: dark
                      ? const Color(0x99202020)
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
                      icon: Icon(Icons.show_chart),
                      label: '流量',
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
        ),
      ),
    );
  }
}
