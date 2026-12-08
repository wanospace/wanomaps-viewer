import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../projects/project_library.dart';
import '../userdata/annotation_sheets.dart';
import '../userdata/export_ui.dart';
import '../userdata/points_polygon_sheet.dart';
import '../userdata/providers.dart';
import '../userdata/track.dart';
import '../map/map_target.dart';
import 'brand.dart';
import 'i18n.dart';
import 'theme.dart';
import 'whats_new.dart' show kTagline;

/// Tabs of the app shell, in navigation-bar order.
const kTabHome = 0, kTabMap = 1, kTabWorkspace = 2, kTabSettings = 3;

final currentTabProvider = StateProvider<int>((ref) => kTabHome); // the app opens on the menu

/// Bumped to ask the map to open Map intelligence (from the Workspace shortcut and the menu).
final intelRequestProvider = StateProvider<int>((ref) => 0);

/// Start screen: one big "go to the map" card and a grid of the main tasks.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = WanoColors.of(context);
    final onAccent = Theme.of(context).colorScheme.onPrimary;
    final t = Theme.of(context).textTheme;
    final project = ref.watch(openProjectProvider);
    final anns = ref.watch(annotationsProvider);
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    void go(int tab) => ref.read(currentTabProvider.notifier).state = tab;

    Future<void> polygonFromPoints() async {
      final draft = await showPolygonFromPoints(context, anns);
      if (draft == null || !context.mounted) return;
      final a = await showAnnotationForm(context, draft, title: tr('Save polygon'));
      if (a == null) return;
      ref.read(annotationsProvider.notifier).upsert(a);
      ref.read(mapTargetProvider.notifier).state = MapTarget.geometry(a.geometry);
      go(kTabMap);
    }

    final tiles = [
      (Icons.folder_open_outlined, tr('Projects & files'), tr('Open a WMP, KML, SHP or GeoPDF'), () => go(kTabWorkspace)),
      (Icons.insights_outlined, tr('Map intelligence'), tr('Fire, rain, land cover, water'), () {
        go(kTabMap);
        ref.read(intelRequestProvider.notifier).state++;
      }),
      (Icons.scatter_plot_outlined, tr('Polygon from points'), tr('Field corners become one area'), polygonFromPoints),
      (Icons.ios_share, tr('Export my data'), trf('{n} item(s) · {t} track(s)', {'n': anns.length, 't': tracks.length}),
          () => exportUserData(context, annotations: anns, tracks: tracks, baseName: 'WanoMaps data')),
      (Icons.settings_outlined, tr('Settings'), tr('Basemap, language, tools'), () => go(kTabSettings)),
    ];

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(Space.l, Space.xl, Space.l, Space.xl), children: [
          Row(children: [
            WanoMark(size: 44, color: c.accent),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                WanoWordmark(size: 26, color: c.text),
                const SizedBox(height: Space.xs),
                Text(tr(kTagline), style: t.bodyMedium?.copyWith(color: c.text2)),
              ]),
            ),
          ]),
          const SizedBox(height: Space.xl),
          // primary action: the map, with the open project if there is one
          Material(
            color: c.accent,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => go(kTabMap),
              child: Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Row(children: [
                  Icon(Icons.map_outlined, size: 36, color: onAccent),
                  const SizedBox(width: Space.l),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Open map'), style: t.titleLarge?.copyWith(color: onAccent, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                        project == null ? tr('Mark, measure, draw and track') : trf('Project: {name}', {'name': project.name}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(color: onAccent.withValues(alpha: 0.85)),
                      ),
                    ]),
                  ),
                  Icon(Icons.arrow_forward, color: onAccent),
                ]),
              ),
            ),
          ),
          const SizedBox(height: Space.l),
          LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth > 560 ? 3 : 2;
            final w = (box.maxWidth - Space.m * (cols - 1)) / cols;
            return Wrap(spacing: Space.m, runSpacing: Space.m, children: [
              for (final (icon, title, sub, onTap) in tiles)
                SizedBox(
                  width: w,
                  child: Material(
                    color: c.surface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: onTap,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 128),
                        padding: const EdgeInsets.all(Space.l),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                            child: Icon(icon, color: c.accent),
                          ),
                          const SizedBox(height: Space.m),
                          Text(title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(color: c.text2)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]);
          }),
        ]),
      ),
    );
  }
}
