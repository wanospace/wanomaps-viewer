/// Forecast sheet for one place (Open-Meteo). Every value is labelled as a forecast; missing values show
/// as "—", never as 0.
library;

import '../app/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import 'connectors/air.dart';
import 'connectors/weather.dart';
import 'dataset.dart';
import 'intel_controller.dart';
import 'intel_sheets.dart';

Future<void> showWeatherSheet(BuildContext context, {required double lon, required double lat}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, sc) => WeatherView(lon: lon, lat: lat, scroll: sc, place: tr('Map centre')),
      ),
    );

IconData weatherIcon(int? code) => switch (code) {
      0 || 1 => Icons.wb_sunny_outlined,
      2 => Icons.wb_cloudy_outlined,
      3 => Icons.cloud_outlined,
      45 || 48 => Icons.foggy,
      51 || 53 || 55 || 56 || 57 || 61 || 80 => Icons.grain,
      63 || 65 || 66 || 67 || 81 || 82 => Icons.water_drop_outlined,
      95 || 96 || 99 => Icons.thunderstorm_outlined,
      71 || 73 || 75 || 77 || 85 || 86 => Icons.ac_unit,
      _ => Icons.help_outline,
    };

String _n(double? v, {int digits = 0, String unit = ''}) => v == null ? '—' : '${v.toStringAsFixed(digits)}$unit';
String _two(int v) => v.toString().padLeft(2, '0');

/// The forecast for one place: in a sheet, or as the Weather tab ([hero]: a large card for now, no title).
class WeatherView extends ConsumerStatefulWidget {
  const WeatherView({super.key, required this.lon, required this.lat, this.scroll, required this.place, this.hero = false});
  final double lon, lat;
  final ScrollController? scroll;
  final String place; // where the position comes from, e.g. "Your location"
  final bool hero;

  @override
  ConsumerState<WeatherView> createState() => _WeatherViewState();
}

class _WeatherViewState extends ConsumerState<WeatherView> {
  late Future<WeatherForecast> _f = ref.read(intelProvider.notifier).weatherAt(widget.lon, widget.lat);
  late Future<AirQuality> _air = ref.read(intelProvider.notifier).airAt(widget.lon, widget.lat);

  @override
  void didUpdateWidget(WeatherView old) {
    super.didUpdateWidget(old);
    // GPS moves a little all the time; ask again only when the place changes by about 1 km
    if ((old.lon - widget.lon).abs() > 0.01 || (old.lat - widget.lat).abs() > 0.01) {
      _f = ref.read(intelProvider.notifier).weatherAt(widget.lon, widget.lat);
      _air = ref.read(intelProvider.notifier).airAt(widget.lon, widget.lat);
    }
  }

  void _reload() => setState(() {
        _f = ref.read(intelProvider.notifier).weatherAt(widget.lon, widget.lat, force: true);
        _air = ref.read(intelProvider.notifier).airAt(widget.lon, widget.lat, force: true);
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fc = Theme.of(context).extension<DataColors>()!.forecast;
    return FutureBuilder<WeatherForecast>(
      future: _f,
      builder: (context, snap) {
        final head = <Widget>[
          Row(children: [
            Expanded(child: Text(widget.hero ? tr('Forecast') : tr('Weather forecast'), style: widget.hero ? t.titleMedium : t.titleLarge)),
            IconButton(tooltip: tr('Refresh'), onPressed: snap.connectionState == ConnectionState.done ? _reload : null, icon: const Icon(Icons.refresh)),
          ]),
          Wrap(spacing: 6, children: [Tag(tr('Forecast'), color: fc), Tag(widget.place)]),
          const SizedBox(height: 4),
          Text(trf('Around {lat}, {lon} (rounded to about 1 km before asking)', {
            'lat': widget.lat.toStringAsFixed(2),
            'lon': widget.lon.toStringAsFixed(2),
          }), style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 12),
        ];
        if (snap.connectionState != ConnectionState.done) {
          return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            ...head,
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
          ]);
        }
        if (snap.hasError) {
          final e = snap.error;
          return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            ...head,
            Text(trf('No forecast — {reason}', {'reason': tr(e is ConnectorException ? e.message : '$e')}),
                style: TextStyle(color: scheme.error)),
          ]);
        }
        final w = snap.data!;
        final now = w.now;
        return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          ...head,
          if (now != null && widget.hero) _NowHero(now: now, zone: w.zone),
          if (widget.hero) ...[const SizedBox(height: 12), _AirCard(future: _air)],
          if (now != null && !widget.hero)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(weatherIcon(now.code), size: 44, color: scheme.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_n(now.temp, digits: 1, unit: ' °C')} · ${tr(weatherText(now.code))}', style: t.titleMedium),
                      const SizedBox(height: 2),
                      Text(trf('Model value for {time} {zone}', {'time': '${_two(now.time.hour)}:${_two(now.time.minute)}', 'zone': w.zone}),
                          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 6),
                      Text([
                        '${tr('Humidity')} ${_n(now.humidity, unit: '%')}',
                        '${tr('Clouds')} ${_n(now.cloud, unit: '%')}',
                        '${tr('Wind')} ${_n(now.wind, unit: ' km/h')} ${tr(windFrom(now.windDir))}'.trim(),
                        '${tr('Rain')} ${_n(now.precip, digits: 1, unit: ' mm')}',
                      ].join(' · '), style: const TextStyle(fontSize: 13)),
                    ]),
                  ),
                ]),
              ),
            ),
          if (w.hours.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(tr('Next 24 hours'), style: t.titleSmall),
            const SizedBox(height: 6),
            SizedBox(
              height: 118,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final h in w.hours)
                  Container(
                    width: 62,
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(Tok.rSmall),
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text('${_two(h.time.hour)}:00', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      Icon(weatherIcon(h.code), size: 22),
                      Text(_n(h.temp, unit: '°'), style: const TextStyle(fontSize: 13)),
                      Text(h.prob == null ? '—' : '${h.prob}%',
                          style: TextStyle(fontSize: 11.5, color: (h.prob ?? 0) >= 50 ? const Color(0xFF1565C0) : scheme.onSurfaceVariant,
                              fontWeight: (h.prob ?? 0) >= 50 ? FontWeight.w700 : FontWeight.w400)),
                      Text(_n(h.precip, digits: 1, unit: ' mm'), style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant)),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(trf('Times in {zone}. Percent = chance of rain in that hour; mm = expected amount.', {'zone': w.zone}),
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          if (w.days.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(tr('Next days'), style: t.titleSmall),
            for (final d in w.days)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(weatherIcon(d.code)),
                title: Text('${_dayName(d.date)} · ${tr(weatherText(d.code))}'),
                subtitle: Text([
                  '${_n(d.tmin, unit: '°')} – ${_n(d.tmax, unit: '°C')}',
                  '${tr('Rain')} ${_n(d.precip, digits: 1, unit: ' mm')}',
                  '${tr('chance')} ${d.prob == null ? '—' : '${d.prob}%'}',
                ].join(' · ')),
              ),
          ],
          const SizedBox(height: 10),
          Text(
            [
              tr('Forecast from weather models, not a measurement. For official warnings follow BMKG.'),
              if (w.fetchedAt != null)
                trf('Downloaded {time} ({ago}){stale}', {
                  'time': hhmm(w.fetchedAt!),
                  'ago': agoText(w.fetchedAt!),
                  'stale': w.stale ? tr(' · offline copy') : '',
                }),
              tr('Source: Open-Meteo.com (CC BY 4.0).'),
            ].join('\n'),
            style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ]);
      },
    );
  }

  String _dayName(DateTime d) {
    final today = DateTime.now();
    if (d.year == today.year && d.month == today.month && d.day == today.day) return tr('Today');
    final tomorrow = today.add(const Duration(days: 1));
    if (d.year == tomorrow.year && d.month == tomorrow.month && d.day == tomorrow.day) return tr('Tomorrow');
    const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return '${tr(names[d.weekday - 1])} ${d.day}/${d.month}';
  }
}

/// The Weather tab's card for now: a large temperature on a sky that matches the weather.
class _NowHero extends StatelessWidget {
  const _NowHero({required this.now, required this.zone});
  final WeatherNow now;
  final String zone;

  @override
  Widget build(BuildContext context) {
    final code = now.code ?? -1;
    final sky = switch (code) {
      95 || 96 || 99 => const [Color(0xFF2B2440), Color(0xFF173D2B)],
      >= 51 && <= 86 => const [Color(0xFF3E6E8E), Color(0xFF173D2B)],
      2 || 3 || 45 || 48 => const [Color(0xFF6B7F86), Color(0xFF173D2B)],
      _ => const [Color(0xFFD9A441), Color(0xFF173D2B)],
    };
    const white = TextStyle(color: Colors.white);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: sky)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_n(now.temp, unit: '°'), style: white.copyWith(fontSize: 64, fontWeight: FontWeight.w300, height: 1)),
              const SizedBox(height: 6),
              Text(tr(weatherText(now.code)), style: white.copyWith(fontSize: 18, fontWeight: FontWeight.w600)),
            ]),
          ),
          Icon(weatherIcon(now.code), size: 64, color: Colors.white),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 16, runSpacing: 6, children: [
          for (final (icon, text) in [
            (Icons.water_drop_outlined, '${tr('Humidity')} ${_n(now.humidity, unit: '%')}'),
            (Icons.cloud_outlined, '${tr('Clouds')} ${_n(now.cloud, unit: '%')}'),
            (Icons.air, '${tr('Wind')} ${_n(now.wind, unit: ' km/h')} ${tr(windFrom(now.windDir))}'.trim()),
            (Icons.umbrella_outlined, '${tr('Rain')} ${_n(now.precip, digits: 1, unit: ' mm')}'),
          ])
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: Colors.white70),
              const SizedBox(width: 4),
              Text(text, style: white.copyWith(fontSize: 13)),
            ]),
        ]),
        const SizedBox(height: 10),
        Text(trf('Model value for {time} {zone}', {'time': '${_two(now.time.hour)}:${_two(now.time.minute)}', 'zone': zone}),
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]),
    );
  }
}

/// Air quality now (US AQI from the CAMS model) with what it means for working outdoors.
class _AirCard extends StatelessWidget {
  const _AirCard({required this.future});
  final Future<AirQuality> future;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: FutureBuilder<AirQuality>(
          future: future,
          builder: (context, snap) {
            final title = Row(children: [
              const Icon(Icons.air, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Air quality'), style: t.titleSmall)),
              Tag(tr('Model estimate')),
            ]);
            if (snap.connectionState != ConnectionState.done) {
              return Column(children: [title, const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator())]);
            }
            if (snap.hasError) {
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                title,
                const SizedBox(height: 8),
                Text(tr('No air quality value right now. Check your internet and refresh.'), style: TextStyle(color: scheme.error)),
              ]);
            }
            final a = snap.data!;
            final band = aqiBand(a.aqi);
            final color = Color(band.color);
            String v(double? x) => x == null ? '—' : x.toStringAsFixed(0);
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title,
              const SizedBox(height: 10),
              Row(children: [
                Container(
                  width: 64,
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Text(a.aqi == null ? '—' : '${a.aqi}', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr(band.name), style: t.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(tr(band.advice), style: t.bodySmall),
                  ]),
                ),
              ]),
              if (a.hours.any((h) => h.$2 != null)) ...[
                const SizedBox(height: 12),
                // next 24 hours as coloured bars: when the air gets better or worse
                SizedBox(
                  height: 36,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final (_, q) in a.hours)
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          height: q == null ? 2 : 6 + 30 * (q.clamp(0, 300) / 300),
                          decoration: BoxDecoration(color: q == null ? scheme.outlineVariant : Color(aqiBand(q).color), borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 2),
                Text(tr('Next 24 hours'), style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
              const SizedBox(height: 10),
              Wrap(spacing: 14, runSpacing: 4, children: [
                for (final (k, x) in [('PM2.5', a.pm25), ('PM10', a.pm10), ('O₃', a.o3), ('NO₂', a.no2), ('SO₂', a.so2)])
                  Text('$k ${v(x)} µg/m³', style: const TextStyle(fontSize: 12.5)),
              ]),
              const SizedBox(height: 8),
              Text(tr('US AQI from the Copernicus CAMS model (about 40 km grid, includes smoke from fires), not a monitoring station. Source: Open-Meteo.com (CC BY 4.0).'),
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ]);
          },
        ),
      ),
    );
  }
}
