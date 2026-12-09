import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_info.dart';
import 'i18n.dart';
import 'theme.dart';
import 'ui.dart';
import 'whats_new.dart';

/// shortcut: the project page doubles as online help until WanoMaps has its own help site.
const kOnlineHelpUrl = 'https://github.com/wanospace/wanomaps-viewer#readme';

/// Quick guide: one section per main task, (title, how).
const kQuickGuide = [
  ('Open a map', 'Home: tap a map under Discover. Workspace: import WMP, PDF, GeoJSON, KML/KMZ, GPX or MBTiles files from the phone.'),
  ('Find your position', 'Tap the target button on the map. Tap it again to follow you; the compass button turns the map with the phone.'),
  (
    'Mark a point',
    'Mark: at the crosshair, at your GPS position, with a stamped photo, or by typing coordinates. Add a name, category, photos and fields.',
  ),
  ('Measure and draw', 'Measure gives distance and area, Draw saves lines and polygons. Move the crosshair and press Add for each point.'),
  ('Record a track', 'Track: Start recording. It keeps recording with the screen locked (a notification shows). Stop & save when you are done.'),
  (
    'Route and navigate',
    'Route: put the crosshair on the destination, press Go, then Start. Distance and time left count down, turns are spoken, and a new route is found when you leave it. The route needs internet.',
  ),
  (
    'Weather and map data',
    'Weather tab: forecast, rain radar, wind and alerts. Layers button on the map: fire hotspots, rainfall, land cover and more. Tap the map to read the values at a point.',
  ),
  ('Print and export', 'The ⋯ button on the map: print a georeferenced PDF. Tracking: Export my data as GPX, KML, KMZ or GeoJSON.'),
];

/// End-user licence agreement shown in the app, (heading, text).
const kLicenseAgreement = [
  ('Agreement', 'By installing or using WanoMaps you agree to these terms. If you do not agree, do not use the app.'),
  (
    'Licence',
    'Wanospace gives you a personal, non-exclusive, non-transferable licence to use WanoMaps on devices you own or control. You may not sell, rent or redistribute the app, or remove its notices.',
  ),
  (
    'Your data',
    'Maps, markers, tracks and photos you make stay on your phone and belong to you or your organisation. WanoMaps sends your position only to the online services you use (for example place search, routing or weather), as described under Privacy & security.',
  ),
  (
    'Map data and services',
    'Basemaps, weather, fire, rainfall and government layers come from third parties and are shown as received. They can be late, incomplete or wrong and are not a replacement for an official survey, permit check or warning from the authorities.',
  ),
  (
    'Field use',
    'Check routes, positions and measurements on site. GPS accuracy depends on the phone and the surroundings. Do not rely on the app alone where safety is at stake.',
  ),
  (
    'No warranty',
    'WanoMaps is provided "as is", without warranty of any kind. As far as the law allows, Wanospace is not liable for loss or damage from using the app or its data.',
  ),
  ('Changes', 'These terms may change with an app update. The version in the app is the one that applies.'),
];

/// Data and services credited in the app (open-source code licences are listed by Flutter).
const kDataCredits = [
  (
    'Basemaps',
    '© OpenStreetMap contributors (ODbL) · Sentinel-2 cloudless by EOX (CC BY-NC-SA 4.0) · OpenTopoMap (CC-BY-SA) · Terrain Tiles (Mapzen, AWS Open Data)',
  ),
  ('Search and routing', 'Nominatim (© OpenStreetMap contributors) · Valhalla routing (FOSSGIS server)'),
  ('Weather', 'Open-Meteo.com (CC BY 4.0) · RainViewer radar · NASA GIBS Himawari infrared'),
  (
    'Environmental data',
    'Fire detections: NASA FIRMS (LANCE/EOSDIS) · Rain: NASA GPM IMERG via NASA GIBS · Monthly rainfall: CHIRPS v3 and CHPclim v2 (Climate Hazards Center, UCSB) · Land cover: Impact Observatory, Microsoft, Esri (CC BY 4.0)',
  ),
  ('Government maps', 'Hydrogeology, mining and plantation permits: BIG Satu Peta · PIPPIB and PBPH: KLHK SIGAP'),
  ('Software', 'Flutter (BSD) · MapLibre Native (BSD) · Open Sans (Apache 2.0)'),
];

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr(title))),
    body: ListView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, 32), children: children),
  );
}

/// Heading + paragraph pairs.
List<Widget> _sections(BuildContext context, List<(String, String)> items, {bool numbered = false}) {
  final t = Theme.of(context).textTheme;
  return [
    for (final (i, (h, body)) in items.indexed) ...[SectionLabel(numbered ? '${i + 1}. ${tr(h)}' : tr(h)), Text(tr(body), style: t.bodyMedium)],
  ];
}

class QuickGuidePage extends StatelessWidget {
  const QuickGuidePage({super.key});

  @override
  Widget build(BuildContext context) => _Page(title: 'Quick guide', children: _sections(context, kQuickGuide, numbered: true));
}

class IntroductionPage extends StatelessWidget {
  const IntroductionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return _Page(
      title: 'Introduction to WanoMaps',
      children: [
        SectionLabel(tr(kTagline)),
        Text(tr(kAppSummary), style: t.bodyMedium),
        SectionLabel(tr('What it does')),
        for (final f in kFeatures)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Icon(Icons.check_circle_outline, size: 16, color: scheme.primary),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(tr(f), style: t.bodyMedium)),
              ],
            ),
          ),
        SectionLabel(tr('Offline and online')),
        Text(
          tr(
            'Your maps, markers, tracks and GPS work without signal. Place search, routing, weather and map data need internet and are kept for a while, so recently viewed data still shows offline.',
          ),
          style: t.bodyMedium,
        ),
      ],
    );
  }
}

class LicenseAgreementPage extends StatelessWidget {
  const LicenseAgreementPage({super.key});

  @override
  Widget build(BuildContext context) => _Page(
    title: 'License agreement',
    children: [
      ..._sections(context, kLicenseAgreement),
      const SizedBox(height: Space.l),
      Text('© ${DateTime.now().year} Wanospace · WanoMaps $kAppVersion', style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class AttributionsPage extends StatelessWidget {
  const AttributionsPage({super.key});

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Third-party attributions',
    children: [
      ..._sections(context, kDataCredits),
      const SizedBox(height: Space.l),
      OutlinedButton.icon(
        icon: const Icon(Icons.code),
        label: Text(tr('Open-source software licences')),
        onPressed: () => showLicensePage(context: context, applicationName: 'WanoMaps', applicationVersion: kAppVersion),
      ),
    ],
  );
}

Future<void> openOnlineHelp(BuildContext context) async {
  final ok = await launchUrl(Uri.parse(kOnlineHelpUrl), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('No browser to open the help page.'))));
  }
}
