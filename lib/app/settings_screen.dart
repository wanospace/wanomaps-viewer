import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../gps/location.dart';
import '../intel/intel_controller.dart';
import '../projects/projects_screen.dart' show humanBytes;
import 'settings.dart';

const kAppVersion = '0.5.0';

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

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const _toolInfo = {
    'mark': (Icons.add_location_alt_outlined, 'Mark', 'Markers at the crosshair'),
    'measure': (Icons.straighten, 'Measure', 'Distance and area'),
    'draw': (Icons.draw_outlined, 'Draw', 'Points, lines, polygons'),
    'track': (Icons.route_outlined, 'Track', 'GPS track recording'),
    'route': (Icons.directions_outlined, 'Route', 'Directions · needs Online services'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Text(text.toUpperCase(), style: t.labelSmall?.copyWith(color: scheme.primary, letterSpacing: 1.1, fontWeight: FontWeight.w700)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(children: [
        header('Appearance'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_outlined, size: 18), label: Text('Auto')),
              ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_outlined, size: 18), label: Text('Light')),
              ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_outlined, size: 18), label: Text('Dark')),
            ],
            selected: {s.theme},
            onSelectionChanged: (v) => notifier.update((x) => x.copyWith(theme: v.first)),
          ),
        ),
        SwitchListTile(
          title: const Text('Degrees, minutes, seconds'),
          subtitle: Text(s.coordFormat == 'dms' ? '0°33′30.7″N' : 'Decimal degrees · 0.55853'),
          value: s.coordFormat == 'dms',
          onChanged: (v) => notifier.update((x) => x.copyWith(coordFormat: v ? 'dms' : 'dd')),
        ),
        header('Map tools'),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text('Show only the tools you use. Hidden tools keep your saved data.'),
        ),
        for (final e in _toolInfo.entries)
          SwitchListTile(
            dense: true,
            secondary: Icon(e.value.$1),
            title: Text(e.value.$2),
            subtitle: Text(e.value.$3),
            value: s.tools.contains(e.key),
            onChanged: (v) => notifier.update((x) => x.copyWith(
                tools: [for (final id in kAllTools) if (id == e.key ? v : x.tools.contains(id)) id])),
          ),
        header('Battery & data'),
        SwitchListTile(
          secondary: const Icon(Icons.battery_saver_outlined),
          title: const Text('Battery saver'),
          subtitle: const Text('My location updates every 3 s instead of every second. Track recording keeps full detail.'),
          value: s.batterySaver,
          onChanged: (v) {
            notifier.update((x) => x.copyWith(batterySaver: v));
            ref.read(locationProvider.notifier).applySettings();
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.public),
          title: const Text('Place search, routing & connection check'),
          subtitle: Text(s.onlineServices
              ? 'On · OpenStreetMap Nominatim and Valhalla (FOSSGIS), only when you ask'
              : 'Off · the app contacts no search or routing service'),
          value: s.onlineServices,
          onChanged: (v) => notifier.update((x) => x.copyWith(onlineServices: v)),
        ),
        const ListTile(
          dense: true,
          subtitle: Text('Online basemaps still load map tiles while you look at them. Pick an offline basemap '
              'or "None" to use no data at all.'),
        ),
        header('Advanced'),
        ExpansionTile(
          leading: const Icon(Icons.layers_outlined),
          title: const Text('Own tile server'),
          subtitle: Text(s.customUrl.isEmpty ? 'Not set' : (s.customName.isEmpty ? 'Custom tiles' : s.customName)),
          children: [
            _TextSetting(
              label: 'Name',
              hint: 'e.g. Company imagery',
              value: s.customName,
              onSaved: (v) => notifier.update((x) => x.copyWith(customName: v.trim())),
            ),
            _TextSetting(
              label: 'Tile URL',
              hint: 'https://…/{z}/{x}/{y}.png',
              value: s.customUrl,
              onSaved: (v) => notifier.update((x) => x.copyWith(customUrl: v.trim())),
            ),
            const ListTile(
              dense: true,
              subtitle: Text('Appears in the basemap list once a valid https URL is set. Use only services you are '
                  'licensed to use. Aerial photos (ECW, GeoTIFF) work best packed into the project with WanoMaps '
                  'Builder — then they work offline.'),
            ),
          ],
        ),
        header('Storage'),
        ListTile(
          leading: const Icon(Icons.sd_storage_outlined),
          title: const Text('Projects and files on this device'),
          subtitle: Text(ref.watch(_storageProvider).when(
              data: humanBytes, loading: () => 'Calculating…', error: (e, _) => 'Unknown')),
        ),
        StatefulBuilder(builder: (context, setState) {
          final ctl = ref.read(intelProvider.notifier);
          return ListTile(
            leading: const Icon(Icons.satellite_alt_outlined),
            title: const Text('Map intelligence cache'),
            subtitle: Text('${humanBytes(ctl.cacheBytes())} · downloaded data is kept up to 40 MB'),
            trailing: TextButton(
              onPressed: () => setState(ctl.clearCache),
              child: const Text('Clear'),
            ),
          );
        }),
        header('About'),
        const ListTile(
          title: Text('WanoMaps Viewer $kAppVersion'),
          subtitle: Text('Map data: © OpenStreetMap contributors · Sentinel-2 cloudless by EOX (CC BY-NC-SA 4.0) · '
              'Terrain Tiles (Mapzen, AWS Open Data) · OpenTopoMap (CC-BY-SA) · Fire detections: NASA FIRMS (LANCE/EOSDIS) · '
              'MapLibre · Open Sans (Apache 2.0)'),
        ),
        const SizedBox(height: 32),
      ]),
    );
  }
}

class _TextSetting extends StatefulWidget {
  const _TextSetting({required this.label, required this.hint, required this.value, required this.onSaved, this.obscure = false});
  final String label, hint, value;
  final bool obscure;
  final ValueChanged<String> onSaved;

  @override
  State<_TextSetting> createState() => _TextSettingState();
}

class _TextSettingState extends State<_TextSetting> {
  late final c = TextEditingController(text: widget.value);
  late bool hidden = widget.obscure;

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
          obscureText: hidden,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            border: const OutlineInputBorder(),
            suffixIcon: widget.obscure
                ? IconButton(
                    icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => hidden = !hidden),
                  )
                : null,
          ),
          onSubmitted: widget.onSaved,
          onTapOutside: (_) {
            if (c.text != widget.value) widget.onSaved(c.text);
            FocusScope.of(context).unfocus();
          },
        ),
      );
}
