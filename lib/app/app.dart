import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

export 'home_screen.dart' show currentTabProvider, intelRequestProvider, kTabHome, kTabMap, kTabWeather, kTabWorkspace, kTabSettings;

import '../map/map_screen.dart';
import '../projects/projects_screen.dart';
import 'brand.dart';
import 'home_screen.dart';
import 'i18n.dart';
import 'settings.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'whats_new.dart' show kTagline;
import '../gps/location.dart';
import '../intel/weather_alerts.dart';
import '../intel/weather_screen.dart';

/// Clean map view: every button hidden so the whole screen shows the map.
final cleanMapProvider = StateProvider<bool>((ref) => false);

class WanoMapsApp extends ConsumerWidget {
  const WanoMapsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(settingsProvider.select((s) => s.language));
    appLanguage = lang;
    return MaterialApp(
      // a new key rebuilds every screen in the new language (const widgets would keep the old text)
      key: ValueKey(lang),
      title: 'WanoMaps',
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('id')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(settingsProvider.select((s) => s.themeMode)),
      home: SplashOverlay(tagline: tr(kTagline), child: const _Shell()),
    );
  }
}

class _Shell extends ConsumerWidget {
  const _Shell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(currentTabProvider);
    // weather alerts check the forecast for the last place the phone was seen
    ref.listen(locationProvider.select((g) => g.position), (_, pos) {
      if (pos != null) rememberFix(pos.longitude, pos.latitude);
    });
    final clean = ref.watch(cleanMapProvider) && tab == kTabMap;
    return Scaffold(
      // the map keeps its size when a keyboard opens (a resize redraws it blank for a moment)
      resizeToAvoidBottomInset: tab != kTabMap,
      body: IndexedStack(index: tab, children: const [HomeScreen(), MapScreen(), WeatherScreen(), ProjectsScreen(), SettingsScreen()]),
      bottomNavigationBar: clean
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => ref.read(currentTabProvider.notifier).state = i,
              destinations: [
                NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: tr('Home')),
                NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: tr('Maps')),
                NavigationDestination(icon: Icon(Icons.wb_cloudy_outlined), selectedIcon: Icon(Icons.wb_cloudy), label: tr('Weather')),
                NavigationDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder), label: tr('Workspace')),
                NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: tr('Settings')),
              ],
            ),
    );
  }
}
