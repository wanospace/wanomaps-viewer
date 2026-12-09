import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';

import 'app_info.dart';
import 'brand.dart';
import 'help_legal.dart';
import 'quick_guide.dart';
import 'whats_new.dart';

import '../account/account.dart';
import '../account/account_screen.dart';
import '../gps/location.dart';
import '../intel/intel_controller.dart';
import '../projects/projects_screen.dart' show humanBytes;
import 'settings.dart';
import 'theme.dart';
import 'ui.dart';
import './i18n.dart';


final _storageProvider = FutureProvider.autoDispose<int>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  var total = 0;
  final root = Directory('${docs.path}/wanomaps');
  if (root.existsSync()) {
    for (final f in root.listSync(recursive: true, followLinks: false).whereType<File>()) {
      total += f.lengthSync();
    }
  }
  return total;
});

final _permissionProvider = FutureProvider.autoDispose<LocationPermission>((ref) => Geolocator.checkPermission());

const _toolInfo = {
  'mark': (Icons.add_location_alt_outlined, 'Mark', 'Markers at the crosshair, your GPS position or typed coordinates'),
  'measure': (Icons.straighten, 'Measure', 'Distance and area'),
  'draw': (Icons.draw_outlined, 'Draw', 'Points, lines, polygons'),
  'track': (Icons.route_outlined, 'Track', 'GPS track recording'),
  'route': (Icons.directions_outlined, 'Route', 'Directions · needs Online services'),
};

String _themeLabel(String t) => switch (t) { 'light' => 'Light', 'dark' => 'Dark', _ => 'Auto' };
String _coordLabel(String f) => switch (f) { 'dms' => 'Degrees, minutes, seconds', 'utm' => 'UTM', _ => 'Decimal degrees' };
String _labelSizeLabel(String s) => switch (s) { 'small' => 'Small', 'large' => 'Large', _ => 'Normal' };
String _markerLabel(String s) => switch (s) { 'crosshair' => 'At the crosshair', 'gps' => 'At my GPS position', _ => 'Ask each time' };

/// Settings: one short menu; every group opens its own page.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final perm = ref.watch(_permissionProvider).value;
    final storage = ref.watch(_storageProvider).value;
    final toolsOn = kAllTools.where(s.tool).length;
    final acc = ref.watch(accountProvider);
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)).then((_) {
          ref.invalidate(_permissionProvider);
          ref.invalidate(_storageProvider);
        });
    return Scaffold(
      appBar: AppBar(title: Text(tr('Settings'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (acc.available)
          _Group(children: [
            _MenuTile(
              icon: acc.isMember ? Icons.workspace_premium : Icons.account_circle_outlined,
              title: acc.isMember ? acc.displayName : tr(kMemberLimits ? 'Sign in or become a member' : 'Sign in'),
              summary: acc.isMember
                  ? trf('Member · {email}', {'email': acc.email})
                  : tr(kMemberLimits ? 'Free · more PDF/WMP files, fire detections, topographic map' : 'Optional · news and update emails'),
              onTap: () => open(const AccountScreen()),
            ),
          ]),
        _Group(title: tr('General'), children: [
          _MenuTile(
            icon: Icons.palette_outlined,
            title: tr('Appearance'),
            summary: trf('{theme} · {coord} · {size} labels',
                {'theme': tr(_themeLabel(s.theme)), 'coord': tr(_coordLabel(s.coordFormat)), 'size': tr(_labelSizeLabel(s.labelSize))}),
            onTap: () => open(const _AppearancePage()),
          ),
          _MenuTile(
            icon: Icons.translate,
            title: tr('Language'),
            summary: s.language == 'id' ? 'Bahasa Indonesia' : 'English',
            onTap: () => open(const _LanguagePage()),
          ),
        ]),
        _Group(title: tr('Map'), children: [
          _MenuTile(
            icon: Icons.handyman_outlined,
            title: tr('Map tools'),
            summary: trf('{on} of {all} on · Mark: {mark}', {'on': toolsOn, 'all': kAllTools.length, 'mark': tr(_markerLabel(s.markerSource)).toLowerCase()}),
            onTap: () => open(const _ToolsPage()),
          ),
          _MenuTile(
            icon: Icons.add_to_photos_outlined,
            title: tr('Own basemap server'),
            summary: s.customUrl.isEmpty ? tr('Add your company\'s tile server as a basemap') : trf('Own tile server: {name}', {'name': s.customName.isEmpty ? tr('set') : s.customName}),
            onTap: () => open(const _AdvancedPage()),
          ),
        ]),
        _Group(title: tr('Phone'), children: [
          _MenuTile(
            icon: Icons.battery_saver_outlined,
            title: tr('Battery & data'),
            summary: '${tr(s.batterySaver ? 'Battery saver on' : 'Battery saver off')} · '
                '${tr(s.onlineServices ? 'online search & routing on' : 'online search & routing off')}',
            onTap: () => open(const _BatteryPage()),
          ),
          _MenuTile(
            icon: Icons.sd_storage_outlined,
            title: tr('Storage'),
            summary: storage == null ? tr('Calculating…') : trf('{size} of projects and files', {'size': humanBytes(storage)}),
            onTap: () => open(const _StoragePage()),
          ),
          _MenuTile(
            icon: Icons.shield_outlined,
            title: tr('Privacy & security'),
            summary: tr(switch (perm) {
              LocationPermission.always || LocationPermission.whileInUse =>
                accountsAvailable ? 'Location allowed · account optional, no tracking' : 'Location allowed · no tracking',
              LocationPermission.denied || LocationPermission.deniedForever =>
                accountsAvailable ? 'Location not allowed · account optional, no tracking' : 'Location not allowed · no tracking',
              _ => accountsAvailable ? 'Account optional, no tracking' : 'No account, no tracking',
            }),
            onTap: () => open(const _PrivacyPage()),
          ),
        ]),
        _Group(title: tr('Help'), children: [
          _MenuTile(
            icon: Icons.menu_book_outlined,
            title: tr('Quick guide'),
            summary: tr('Open a map, mark, measure, track, route and print'),
            onTap: () => open(const QuickGuidePage()),
          ),
          _MenuTile(
            icon: Icons.waving_hand_outlined,
            title: tr('Introduction to WanoMaps'),
            summary: tr('What the app is for and what it can do'),
            onTap: () => open(const IntroductionPage()),
          ),
          _MenuTile(
            icon: Icons.open_in_new,
            title: tr('Online help'),
            summary: tr('Help pages on the web · needs internet'),
            onTap: () => openOnlineHelp(context),
          ),
        ]),
        _Group(title: tr('Legal'), children: [
          _MenuTile(
            icon: Icons.gavel_outlined,
            title: tr('View license agreement'),
            summary: tr('Terms for using WanoMaps'),
            onTap: () => open(const LicenseAgreementPage()),
          ),
          _MenuTile(
            icon: Icons.copyright_outlined,
            title: tr('Third-party attributions'),
            summary: tr('Map data, services and open-source software'),
            onTap: () => open(const AttributionsPage()),
          ),
        ]),
        _Group(children: [
          _MenuTile(
            icon: Icons.info_outline,
            title: tr('About'),
            summary: trf('WanoMaps {v} · what it does, what\'s new, credits', {'v': kAppVersion}),
            onTap: () => open(const _AboutPage()),
          ),
        ]),
      ]),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children, this.title});
  final List<Widget> children;
  final String? title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) SectionLabel(title!) else const SizedBox(height: Space.l),
          Panel(children: children),
        ]),
      );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.icon, required this.title, required this.summary, required this.onTap});
  final IconData icon;
  final String title, summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon),
        title: Text(tr(title)),
        subtitle: Text(tr(summary), maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Icon(Icons.chevron_right, color: WanoColors.of(context).muted),
        onTap: onTap,
      );
}

/// A settings sub-page: app bar + list.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(title))),
        body: ListView(padding: const EdgeInsets.only(bottom: 32), children: children),
      );
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => SectionLabel(tr(text), padding: const EdgeInsets.fromLTRB(Space.l, Space.xl, Space.l, Space.s));
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(tr(text), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: WanoColors.of(context).muted)),
      );
}

/// Radio choices without the deprecated RadioListTile.groupValue API.
class _Choice<T> extends StatelessWidget {
  const _Choice({required this.value, required this.selected, required this.title, this.subtitle, this.icon, required this.onTap, this.enabled = true});
  final T value, selected;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final ValueChanged<T> onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final on = value == selected;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      enabled: enabled,
      leading: icon == null ? null : Icon(icon),
      title: Text(tr(title)),
      subtitle: subtitle == null ? null : Text(tr(subtitle!)),
      trailing: Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: on ? scheme.primary : scheme.outline),
      onTap: enabled ? () => onTap(value) : null,
    );
  }
}

// ---------------------------------------------------------------------------------------- pages

class _AppearancePage extends ConsumerWidget {
  const _AppearancePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return _Page(title: tr('Appearance'), children: [
      const _Header('Theme'),
      for (final (v, label, icon) in const [
        ('system', 'Auto', Icons.brightness_auto_outlined),
        ('light', 'Light', Icons.light_mode_outlined),
        ('dark', 'Dark', Icons.dark_mode_outlined),
      ])
        _Choice(
          value: v,
          selected: s.theme,
          title: label,
          subtitle: v == 'system' ? 'Follows the phone setting' : null,
          icon: icon,
          onTap: (v) => n.update((x) => x.copyWith(theme: v)),
        ),
      const _Header('Coordinates'),
      for (final (v, example) in const [
        ('dd', '0.743479, 117.383083'),
        ('dms', '0°44′36.53″N, 117°22′59.10″E'),
        ('utm', '50N 542624 82179'),
      ])
        _Choice(
          value: v,
          selected: s.coordFormat,
          title: _coordLabel(v),
          subtitle: example,
          onTap: (v) => n.update((x) => x.copyWith(coordFormat: v)),
        ),
      const _Note('You can also tap the coordinate box on the map to switch. Typed coordinates are understood in '
          'every format.'),
      const _Header('Map labels'),
      for (final v in const ['small', 'normal', 'large'])
        _Choice(
          value: v,
          selected: s.labelSize,
          title: _labelSizeLabel(v),
          subtitle: v == 'normal' ? 'Recommended' : null,
          onTap: (v) => n.update((x) => x.copyWith(labelSize: v)),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Text(tr('Village  ·  River'), style: TextStyle(fontSize: 10 * s.labelScale, fontWeight: FontWeight.w700)),
      ),
      const _Note('Names written on the map from your project files. Small print labels are enlarged so they stay readable.'),
    ]);
  }
}

class _ToolsPage extends ConsumerWidget {
  const _ToolsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return _Page(title: tr('Map tools'), children: [
      const _Note('Show only the tools you use. Hidden tools keep your saved data.'),
      for (final e in _toolInfo.entries)
        SwitchListTile(
          secondary: Icon(e.value.$1),
          title: Text(tr(e.value.$2)),
          subtitle: Text(tr(e.value.$3)),
          value: s.tools.contains(e.key),
          onChanged: (v) => n.update(
              (x) => x.copyWith(tools: [for (final id in kAllTools) if (id == e.key ? v : x.tools.contains(id)) id])),
        ),
      const _Header('Mark button'),
      for (final (v, icon, sub) in const [
        ('ask', Icons.help_outline, 'Choose crosshair, GPS or typed coordinates every time'),
        ('crosshair', Icons.center_focus_strong_outlined, 'Fastest: the point you aim at with the map'),
        ('gps', Icons.my_location, 'Where you are standing'),
      ])
        _Choice(
          value: v,
          selected: s.markerSource,
          title: _markerLabel(v),
          subtitle: sub,
          icon: icon,
          enabled: s.tools.contains('mark'),
          onTap: (v) => n.update((x) => x.copyWith(markerSource: v)),
        ),
      const _Note('Long-press Mark to see all choices, whatever is set here.'),
      const _Header('Marker photos'),
      SwitchListTile(
        secondary: const Icon(Icons.photo_library_outlined),
        title: Text(tr('Also save to the phone gallery')),
        subtitle: Text(tr('Album "WanoMaps". The photo always stays with its marker in the app.')),
        value: s.photoToGallery,
        onChanged: (v) => n.update((x) => x.copyWith(photoToGallery: v)),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.place_outlined),
        title: Text(tr('Write the place name on the photo')),
        subtitle: Text(tr('Village, district and province from OpenStreetMap. Needs internet: the photo position is sent to OpenStreetMap Nominatim. Without signal the line is left out.')),
        value: s.photoPlaceName,
        onChanged: (v) => n.update((x) => x.copyWith(photoPlaceName: v)),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.terrain_outlined),
        title: Text(tr('Write the elevation on the photo')),
        subtitle: Text(tr('GPS altitude, often 10–30 m off. It is always kept in the photo data (EXIF).')),
        value: s.photoAltitude,
        onChanged: (v) => n.update((x) => x.copyWith(photoAltitude: v)),
      ),
    ]);
  }
}

class _BatteryPage extends ConsumerWidget {
  const _BatteryPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return _Page(title: tr('Battery & data'), children: [
      SwitchListTile(
        secondary: const Icon(Icons.battery_saver_outlined),
        title: Text(tr('Battery saver')),
        subtitle: Text(tr('My location updates every 3 s instead of every second. Track recording keeps full detail.')),
        value: s.batterySaver,
        onChanged: (v) {
          n.update((x) => x.copyWith(batterySaver: v));
          ref.read(locationProvider.notifier).applySettings();
        },
      ),
      SwitchListTile(
        secondary: const Icon(Icons.public),
        title: Text(tr('Place search, routing & connection check')),
        subtitle: Text(s.onlineServices
            ? 'On · OpenStreetMap Nominatim and Valhalla (FOSSGIS), only when you ask'
            : 'Off · the app contacts no search or routing service'),
        value: s.onlineServices,
        onChanged: (v) => n.update((x) => x.copyWith(onlineServices: v)),
      ),
      const _Note('Online basemaps still load map tiles while you look at them. Pick an offline basemap or "None" '
          'to use no data at all. Map intelligence layers (fire detections) download only while switched on and '
          'are kept for offline use.'),
      const _Note('The app pauses GPS and data refresh while it is in the background (except track recording).'),
    ]);
  }
}

class _PrivacyPage extends ConsumerWidget {
  const _PrivacyPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perm = ref.watch(_permissionProvider);
    final s = ref.watch(settingsProvider);
    final allowed = switch (perm.value) { LocationPermission.always || LocationPermission.whileInUse => true, _ => false };
    return _Page(title: tr('Privacy & security'), children: [
      const _Header('Location'),
      ListTile(
        leading: Icon(allowed ? Icons.location_on_outlined : Icons.location_off_outlined),
        title: Text(switch (perm.value) {
          LocationPermission.always => 'Allowed all the time',
          LocationPermission.whileInUse => 'Allowed while using the app',
          LocationPermission.deniedForever => 'Blocked',
          LocationPermission.denied => 'Not allowed yet',
          _ => 'Checking…',
        }),
        subtitle: Text(tr('Used for My location, GPS markers and track recording. Your position is never sent anywhere.')),
        trailing: TextButton(
          onPressed: () async {
            await Geolocator.openAppSettings();
            ref.invalidate(_permissionProvider);
          },
          child: Text(tr('Change')),
        ),
      ),
      const _Header('What leaves your phone'),
      _Fact(Icons.map_outlined, 'Online basemaps', 'Map tiles for the area you look at, from the basemap provider.'),
      _Fact(Icons.search, 'Place search & routing',
          s.onlineServices ? 'Only the text or points you search for, when you ask.' : 'Off — nothing is sent.'),
      _Fact(Icons.local_fire_department_outlined, 'Fire detections',
          'A public NASA file is downloaded while the layer is on. No location or identity is sent.'),
      _Fact(Icons.layers_outlined, 'Rain and land cover layers',
          'While switched on, map pictures for the area you look at are loaded from NASA (rain) and Esri (land cover), like basemap tiles. Monthly rainfall reads public CHIRPS files from UC Santa Barbara; no location or identity is sent.'),
      _Fact(Icons.wb_cloudy_outlined, 'Weather forecast',
          'Only when you ask: the map centre, rounded to about 1 km, is sent to Open-Meteo.'),
      _Fact(Icons.folder_outlined, 'Projects, markers, tracks',
          'Stay on this phone. They leave it only when you export or share them yourself.'),
      _Fact(Icons.place_outlined, 'Place name on photos',
          'When switched on, the photo position is sent to OpenStreetMap Nominatim to look up the village and district.'),
      if (accountsAvailable)
      _Fact(Icons.account_circle_outlined, 'Account (optional)',
          'Only your email and name are kept on the server (Supabase), readable by you alone. The session is stored encrypted on this phone. You can delete the account in Settings ▸ Account.'),
      const _Note('No analytics, no advertising, no background tracking. The app holds no secret keys and never stores your password.'),
    ]);
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.title, this.text);
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) => ListTile(leading: Icon(icon), title: Text(tr(title)), subtitle: Text(tr(text)));
}

class _LanguagePage extends ConsumerWidget {
  const _LanguagePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(settingsProvider.select((s) => s.language));
    void set(String v) {
      if (v == lang) return;
      ref.read(settingsProvider.notifier).update((s) => s.copyWith(language: v));
    }

    return _Page(title: 'Language', children: [
      _Choice(value: 'en', selected: lang, title: 'English', onTap: set),
      _Choice(value: 'id', selected: lang, title: 'Bahasa Indonesia', onTap: set),
      const _Note('App menus and messages only. Project content (layer names, attributes, labels) is always shown '
          'exactly as it was made.'),
    ]);
  }
}

class _StoragePage extends ConsumerStatefulWidget {
  const _StoragePage();

  @override
  ConsumerState<_StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<_StoragePage> {
  @override
  Widget build(BuildContext context) {
    final ctl = ref.read(intelProvider.notifier);
    return _Page(title: tr('Storage'), children: [
      ListTile(
        leading: const Icon(Icons.folder_outlined),
        title: Text(tr('Projects and files on this device')),
        subtitle: Text(ref.watch(_storageProvider).when(data: humanBytes, loading: () => 'Calculating…', error: (e, _) => 'Unknown')),
      ),
      ListTile(
        leading: const Icon(Icons.satellite_alt_outlined),
        title: Text(tr('Map intelligence cache')),
        subtitle: Text('${humanBytes(ctl.cacheBytes())} · downloaded data is kept up to 40 MB'),
        trailing: TextButton(onPressed: () => setState(ctl.clearCache), child: Text(tr('Clear'))),
      ),
      const _Note('Remove projects and files from the Library (⋮ menu on each item).'),
    ]);
  }
}

class _AdvancedPage extends ConsumerWidget {
  const _AdvancedPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return _Page(title: tr('Own basemap server'), children: [
      const _Header('Own tile server'),
      _TextSetting(
        label: tr('Name'),
        hint: 'e.g. Company imagery',
        value: s.customName,
        onSaved: (v) => n.update((x) => x.copyWith(customName: v.trim())),
      ),
      _TextSetting(
        label: tr('Tile URL'),
        hint: 'https://…/{z}/{x}/{y}.png',
        value: s.customUrl,
        onSaved: (v) => n.update((x) => x.copyWith(customUrl: v.trim())),
      ),
      const _Note('Appears in the basemap list once a valid https URL is set. Use only services you are licensed to '
          'use. Aerial photos (ECW, GeoTIFF) work best packed into the project with WanoMaps Builder — then they '
          'work offline.'),
    ]);
  }
}

class _AboutPage extends StatelessWidget {
  const _AboutPage();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _Page(title: tr('About'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Column(children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(color: kBrandDark, borderRadius: BorderRadius.circular(22)),
            alignment: Alignment.center,
            child: const WanoMark(size: 62),
          ),
          const SizedBox(height: 14),
          WanoWordmark(size: 28, color: dark ? kBrandGold : kBrandDark),
          const SizedBox(height: 6),
          Text(tr(kTagline), style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 0.3)),
          const SizedBox(height: 4),
          Text(trf('Version {v}', {'v': kAppVersion}), style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ]),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text(tr(kAppSummary))),
      const _Header('What it does'),
      for (final f in kFeatures)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.check_circle_outline, size: 16, color: scheme.primary)),
            const SizedBox(width: 10),
            Expanded(child: Text(tr(f), style: t.bodyMedium)),
          ]),
        ),
      const _Header('What\'s new'),
      // only the newest version; older notes stay in whats_new.dart and docs/
      for (final (i, r) in kReleases.take(1).indexed)
        ExpansionTile(
          initiallyExpanded: i == 0,
          shape: const Border(),
          title: Text('${r.version} · ${tr(r.title)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          children: [
            for (final (k, n) in r.notes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 74,
                    margin: const EdgeInsets.only(top: 1, right: 10),
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: switch (k) {
                        NoteKind.added => scheme.primaryContainer,
                        NoteKind.improved => scheme.secondaryContainer,
                        NoteKind.fixed => scheme.tertiaryContainer,
                      },
                    ),
                    child: Text(tr(k.label), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                  Expanded(child: Text(tr(n), style: t.bodySmall?.copyWith(fontSize: 13))),
                ]),
              ),
          ],
        ),
      const _Header('Map data & credits'),
      _Note('© OpenStreetMap contributors · Sentinel-2 cloudless by EOX (CC BY-NC-SA 4.0) · Terrain Tiles (Mapzen, '
          'AWS Open Data) · OpenTopoMap (CC-BY-SA) · Fire detections: NASA FIRMS (LANCE/EOSDIS) · Rain: NASA GPM '
          'IMERG via NASA GIBS · Monthly rainfall: CHIRPS v3 and CHPclim v2 (Climate Hazards Center, UCSB) · Land cover: Impact Observatory, Microsoft, Esri (CC BY 4.0) · Weather: Open-Meteo.com '
          '(CC BY 4.0) · Hydrogeology, mining and plantation permits: BIG Satu Peta · PIPPIB and PBPH: KLHK SIGAP · MapLibre · Open Sans (Apache 2.0)'),
    ]);
  }
}

class _TextSetting extends StatefulWidget {
  const _TextSetting({required this.label, required this.hint, required this.value, required this.onSaved});
  final String label, hint, value;
  final ValueChanged<String> onSaved;

  @override
  State<_TextSetting> createState() => _TextSettingState();
}

class _TextSettingState extends State<_TextSetting> {
  late final c = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _TextSetting old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && c.text != widget.value) c.text = widget.value;
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: TextField(
          controller: c,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, border: const OutlineInputBorder()),
          onSubmitted: widget.onSaved,
          onTapOutside: (_) {
            if (c.text != widget.value) widget.onSaved(c.text);
            FocusScope.of(context).unfocus();
          },
        ),
      );
}
