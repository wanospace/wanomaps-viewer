import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../map/basemaps.dart';

/// Map tools that can be switched off to keep the screen (and the phone) light.
const kAllTools = ['mark', 'measure', 'draw', 'track', 'route'];

/// Coordinate display formats, in the order the map readout cycles through them.
String nextCoordFormat(String f) => switch (f) { 'dd' => 'dms', 'dms' => 'utm', _ => 'dd' };

/// User settings, stored as one small JSON file (no extra plugin).
class AppSettings {
  const AppSettings({
    this.basemap = kDefaultBasemap,
    this.customUrl = '',
    this.customName = '',
    this.coordFormat = 'dd',
    this.theme = 'system',
    this.tools = kAllTools,
    this.onlineServices = true,
    this.batterySaver = false,
    this.labelSize = 'normal',
    this.markerSource = 'ask',
    this.language = 'en',
    this.photoToGallery = true,
    this.photoPlaceName = true,
    this.photoAltitude = false,
    this.refLayers = const [],
    this.refBelow = const [],
  });

  final String basemap, customUrl, customName;
  final String coordFormat; // dd | dms
  final String theme; // system | light | dark
  final List<String> tools; // enabled map tools, see kAllTools
  /// Place search, routing and the connection check. Off = the app never contacts those services.
  final bool onlineServices;
  /// Lighter GPS while only viewing (fix every 3 s / 3 m). Recording is never affected.
  final bool batterySaver;
  /// Size of project labels on the map: small | normal | large. QGIS sizes are made for print and
  /// are often tiny on a phone, so labels never go below a readable minimum.
  final String labelSize;
  /// What the Mark button does: ask | crosshair | gps.
  final String markerSource;
  final bool photoPlaceName; // marker photos: print the place name (asks OpenStreetMap Nominatim)
  final bool photoAltitude; // marker photos: print the GPS altitude (always in EXIF)
  final bool photoToGallery; // marker photos: also save a copy to the phone gallery (album WanoMaps)
  final String language; // 'en' | 'id' (app text only; project content is shown as made)
  /// OpenStreetMap reference layers switched on (roads, rivers; see kRefLayers) and those drawn below the project.
  final List<String> refLayers, refBelow;

  double get labelScale => switch (labelSize) { 'small' => 1.0, 'large' => 1.6, _ => 1.25 };

  bool tool(String id) => tools.contains(id) && (id != 'route' || onlineServices);

  ThemeMode get themeMode => switch (theme) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system };

  BasemapSettings get basemapSettings => basemapSettingsWith(const []);
  BasemapSettings basemapSettingsWith(List<OfflineBasemap> offline) =>
      BasemapSettings(customUrl: customUrl, customName: customName, offline: offline);

  AppSettings copyWith({
    String? basemap,
    String? customUrl,
    String? customName,
    String? coordFormat,
    String? theme,
    List<String>? tools,
    bool? onlineServices,
    bool? batterySaver,
    String? labelSize,
    String? markerSource,
    String? language,
    bool? photoToGallery,
    bool? photoPlaceName,
    bool? photoAltitude,
    List<String>? refLayers,
    List<String>? refBelow,
  }) =>
      AppSettings(
        basemap: basemap ?? this.basemap,
        customUrl: customUrl ?? this.customUrl,
        customName: customName ?? this.customName,
        coordFormat: coordFormat ?? this.coordFormat,
        theme: theme ?? this.theme,
        tools: tools ?? this.tools,
        onlineServices: onlineServices ?? this.onlineServices,
        batterySaver: batterySaver ?? this.batterySaver,
        labelSize: labelSize ?? this.labelSize,
        markerSource: markerSource ?? this.markerSource,
        language: language ?? this.language,
        photoToGallery: photoToGallery ?? this.photoToGallery,
        photoPlaceName: photoPlaceName ?? this.photoPlaceName,
        photoAltitude: photoAltitude ?? this.photoAltitude,
        refLayers: refLayers ?? this.refLayers,
        refBelow: refBelow ?? this.refBelow,
      );

  Map<String, Object?> toJson() => {
        'basemap': basemap,
        'custom_url': customUrl,
        'custom_name': customName,
        'coord_format': coordFormat,
        'theme': theme,
        'tools': tools,
        'online_services': onlineServices,
        'battery_saver': batterySaver,
        'label_size': labelSize,
        'marker_source': markerSource,
        'language': language,
        'photo_to_gallery': photoToGallery,
        'photo_place_name': photoPlaceName,
        'photo_altitude': photoAltitude,
        'ref_layers': refLayers,
        'ref_below': refBelow,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        // 'esri' (Satellite HD with a personal key) was removed in 0.4.0 → fall back to the default
        basemap: switch (j['basemap']) { final String b when b != 'esri' => b, _ => kDefaultBasemap },
        customUrl: j['custom_url'] as String? ?? '',
        customName: j['custom_name'] as String? ?? '',
        coordFormat: j['coord_format'] as String? ?? 'dd',
        theme: j['theme'] as String? ?? 'system',
        tools: j['tools'] is List ? [for (final t in j['tools'] as List) '$t'] : kAllTools,
        onlineServices: j['online_services'] as bool? ?? true,
        batterySaver: j['battery_saver'] as bool? ?? false,
        labelSize: j['label_size'] as String? ?? 'normal',
        markerSource: j['marker_source'] as String? ?? 'ask',
        language: j['language'] == 'id' ? 'id' : 'en',
        photoToGallery: j['photo_to_gallery'] as bool? ?? true,
        photoPlaceName: j['photo_place_name'] as bool? ?? true,
        photoAltitude: j['photo_altitude'] as bool? ?? false,
        refLayers: [for (final x in (j['ref_layers'] as List? ?? const [])) '$x'],
        refBelow: [for (final x in (j['ref_below'] as List? ?? const [])) '$x'],
      );
}

class SettingsNotifier extends Notifier<AppSettings> {
  File? _file;

  @override
  AppSettings build() {
    _load();
    return const AppSettings();
  }

  Future<void> _load() async {
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'settings.json'));
    if (_file!.existsSync()) {
      try {
        state = AppSettings.fromJson(jsonDecode(_file!.readAsStringSync()) as Map<String, dynamic>);
      } on FormatException {
        // damaged settings: keep defaults
      }
    }
  }

  void update(AppSettings Function(AppSettings) change) {
    state = change(state);
    _file?.writeAsStringSync(jsonEncode(state.toJson()));
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// Label glyphs bundled with the app, copied once to app storage so labels work offline.
/// Returns the MapLibre `glyphs` URL template (asset:// on Android, file://…/{fontstack}/{range}.pbf elsewhere).
final glyphsProvider = FutureProvider<String>((ref) async {
  // Android: MapLibre reads straight from the APK assets — nothing to copy, works offline.
  if (Platform.isAndroid) return 'asset://flutter_assets/assets/glyphs/{fontstack}/{range}.pbf';
  const fonts = ['OpenSansRegular', 'OpenSansBold'];
  const ranges = ['0-255', '256-511', '8192-8447'];
  const version = '1';
  final dir = await getApplicationSupportDirectory();
  final root = Directory(p.join(dir.path, 'glyphs'));
  final stamp = File(p.join(root.path, 'version'));
  if (!stamp.existsSync() || stamp.readAsStringSync() != version) {
    for (final f in fonts) {
      Directory(p.join(root.path, f)).createSync(recursive: true);
      for (final r in ranges) {
        final data = await rootBundle.load('assets/glyphs/$f/$r.pbf');
        File(p.join(root.path, f, '$r.pbf')).writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      }
    }
    stamp.writeAsStringSync(version);
  }
  return '${Uri.directory(root.path)}{fontstack}/{range}.pbf';
});
