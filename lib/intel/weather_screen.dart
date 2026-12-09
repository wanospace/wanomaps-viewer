import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../gps/location.dart';
import 'weather_alerts.dart';
import 'weather_map.dart';
import 'weather_sheet.dart';

/// Where the forecast is for when there is no GPS fix yet (Bontang, as on the start screen).
const _fallback = (lon: 117.47, lat: 0.13);

/// Weather tab: the forecast where you are (GPS), or for Bontang until the phone has a fix.
class WeatherScreen extends ConsumerWidget {
  const WeatherScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = WanoColors.of(context);
    final pos = ref.watch(locationProvider).position;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.s),
              child: Text(tr('Weather'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
            const Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: _AlertsCard()),
            const Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: _MapCard()),
            Expanded(
              child: WeatherView(
                lon: pos?.longitude ?? _fallback.lon,
                lat: pos?.latitude ?? _fallback.lat,
                place: pos != null ? tr('Your location') : tr('Bontang · no GPS yet'),
                hero: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Switch for weather alerts, with what they do and a button to check now.
class _AlertsCard extends StatefulWidget {
  const _AlertsCard();

  @override
  State<_AlertsCard> createState() => _AlertsCardState();
}

class _AlertsCardState extends State<_AlertsCard> with WidgetsBindingObserver {
  bool? _on;
  bool _busy = false;
  bool _always = false; // location allowed all the time

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AlertState.load().then((s) => mounted ? setState(() => _on = s.on) : null);
    _readPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // the user may have changed it in the phone settings
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _readPermission();
  }

  Future<void> _readPermission() async {
    final p = await Geolocator.checkPermission();
    if (mounted) setState(() => _always = p == LocationPermission.always);
  }

  /// The user decides: location all the time (alerts follow them) or only while the app is open.
  Future<void> _chooseLocation() async {
    final always = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(tr('Where should alerts be for?'), style: Theme.of(c).textTheme.titleMedium),
            ),
            RadioGroup<bool>(
              groupValue: _always,
              onChanged: (v) => Navigator.pop(c, v),
              child: Column(
                children: [
                  RadioListTile<bool>(
                    value: true,
                    title: Text(tr('Wherever I am (allow location all the time)')),
                    subtitle: Text(
                      tr('Alerts follow you to a new city even when WanoMaps is closed. Android asks you to choose "Allow all the time".'),
                    ),
                  ),
                  RadioListTile<bool>(
                    value: false,
                    title: Text(tr('Where I last opened WanoMaps')),
                    subtitle: Text(tr('Location is used only while the app is open. Open WanoMaps once in a new place to move the alerts there.')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (always == null || always == _always || !mounted) return;
    if (always) {
      // Android grants "all the time" only after "while using the app"; from Android 11 it is chosen in the settings page
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.whileInUse) p = await Geolocator.requestPermission();
      if (p != LocationPermission.always) {
        _snack(tr('In the settings page, open Location and choose "Allow all the time".'));
        await Geolocator.openAppSettings();
      }
    } else {
      // an app cannot lower its own permission: the user does it in the settings page
      _snack(tr('In the settings page, open Location and choose "Allow only while using the app".'));
      await Geolocator.openAppSettings();
    }
    await _readPermission();
  }

  Future<void> _set(bool v) async {
    setState(() => _busy = true);
    final ok = await setWeatherAlerts(v);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _on = v;
    });
    if (!ok) _snack(tr('Notifications are off for WanoMaps. Allow them in the phone settings to get alerts.'));
  }

  Future<void> _checkNow() async {
    setState(() => _busy = true);
    try {
      final sent = await runAlertCheck(force: true);
      _snack(sent.isEmpty ? tr('No new warnings for the next 6 hours.') : trf('{n} warning(s) sent.', {'n': sent.length}));
    } on Object {
      _snack(tr('Could not get the forecast. Check your internet and try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String t) => mounted ? ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t))) : null;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = WanoColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(_on == true ? Icons.notifications_active : Icons.notifications_none, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Weather alerts'), style: t.titleSmall),
                    Text(
                      tr('Storm, heavy rain, heat and bad air in the next hours, where your phone is'),
                      style: t.bodySmall?.copyWith(color: c.text2),
                    ),
                  ],
                ),
              ),
              if (_on == true) IconButton(tooltip: tr('Check now'), onPressed: _busy ? null : _checkNow, icon: const Icon(Icons.refresh)),
              Switch(value: _on ?? false, onChanged: _on == null || _busy ? null : _set),
            ],
          ),
          if (_on == true)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 0, right: 8),
              dense: true,
              leading: Icon(_always ? Icons.my_location : Icons.location_searching, color: c.accent),
              title: Text(tr(_always ? 'Alerts follow you wherever you are' : 'Alerts for where you last opened WanoMaps')),
              subtitle: Text(tr(_always ? 'Location allowed all the time · tap to change' : 'Location only while the app is open · tap to change')),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : _chooseLocation,
            ),
        ],
      ),
    );
  }
}

/// Opens the weather map: radar, clouds, wind, temperature, rain, thunderstorms and waves.
class _MapCard extends StatelessWidget {
  const _MapCard();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => WeatherMapScreen.open(context),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF1F4E6B), kForest])),
          child: Row(
            children: [
              const Icon(Icons.radar, color: kHarvest),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Weather map'), style: t.titleSmall?.copyWith(color: Colors.white)),
                    Text(tr('Radar, clouds, wind, temperature, rain, thunderstorms and waves'), style: t.bodySmall?.copyWith(color: Colors.white70)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
