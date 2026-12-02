import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../map/map_screen.dart';
import '../projects/projects_screen.dart';
import 'not_implemented_screen.dart';
import 'theme.dart';

final currentTabProvider = StateProvider<int>((ref) => 1); // start on Projects until a map is opened

class WanoMapsApp extends StatelessWidget {
  const WanoMapsApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'WanoMaps Viewer',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: const _Shell(),
      );
}

class _Shell extends ConsumerWidget {
  const _Shell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(currentTabProvider);
    return Scaffold(
      body: IndexedStack(index: tab, children: const [
        MapScreen(),
        ProjectsScreen(),
        NotImplementedScreen(title: 'Tracking', milestone: 'Milestone 5 (field tools)',
            features: ['GPS location & accuracy', 'Track recording (background)', 'Track history', 'GPX / KML export']),
        NotImplementedScreen(title: 'Settings', milestone: 'Milestone 4–6',
            features: ['Basemap sources', 'Coordinate format', 'Units', 'Storage management']),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => ref.read(currentTabProvider.notifier).state = i,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Maps'),
          NavigationDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder), label: 'Projects'),
          NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route), label: 'Tracking'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
