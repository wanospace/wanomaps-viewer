import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../projects/projects_screen.dart' show humanBytes;
import 'settings.dart';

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final t = Theme.of(context).textTheme;
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(text, style: t.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(children: [
        header('Satellite imagery'),
        const ListTile(
          dense: true,
          title: Text('Satellite (Sentinel-2) works without setup'),
          subtitle: Text('Free, about 10 m detail, non-commercial licence. For sharper imagery add a key below.'),
        ),
        _TextSetting(
          label: 'ArcGIS API key (Satellite HD)',
          hint: 'From ArcGIS Location Platform (free tier)',
          value: s.esriKey,
          obscure: true,
          onSaved: (v) => notifier.update((x) => x.copyWith(esriKey: v.trim())),
        ),
        header('Custom basemap'),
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
          subtitle: Text('Use only tile services you are licensed to use. Aerial photos (ECW, GeoTIFF) work best '
              'packed into the project with WanoMaps Builder — then they work offline.'),
        ),
        header('Display'),
        SwitchListTile(
          title: const Text('Coordinates in degrees, minutes, seconds'),
          subtitle: Text(s.coordFormat == 'dms' ? '0°33′30.7″N' : 'Decimal degrees · 0.55853'),
          value: s.coordFormat == 'dms',
          onChanged: (v) => notifier.update((x) => x.copyWith(coordFormat: v ? 'dms' : 'dd')),
        ),
        header('Storage'),
        ListTile(
          leading: const Icon(Icons.sd_storage_outlined),
          title: const Text('Projects and files on this device'),
          subtitle: Text(ref.watch(_storageProvider).when(
              data: humanBytes, loading: () => 'Calculating…', error: (e, _) => 'Unknown')),
        ),
        header('About'),
        const ListTile(
          title: Text('WanoMaps Viewer 0.2.0'),
          subtitle: Text('Map data: © OpenStreetMap contributors · Sentinel-2 cloudless by EOX (CC BY-NC-SA 4.0) · '
              'Esri World Imagery (with your key) · MapLibre · Open Sans (Apache 2.0)'),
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
