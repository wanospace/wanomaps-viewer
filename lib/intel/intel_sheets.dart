import '../account/account.dart';
import '../account/account_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/settings.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../geo/geodesy.dart';
import 'analysis.dart';
import 'catalog.dart';
import 'connectors/chirps.dart';
import 'connectors/gov_maps.dart';
import 'connectors/landcover.dart';
import 'connectors/water.dart';
import 'connectors/rain.dart';
import 'connectors/weather.dart' show zoneName;
import 'dataset.dart';
import 'fire_style.dart';
import 'intel_controller.dart';
import '../app/i18n.dart';
import 'weather_sheet.dart';

// ------------------------------------------------------------------ small shared pieces

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 48) return '${d.inHours} h ago';
  return '${d.inDays} days ago';
}

/// "5 min ago" in the app language.
String agoText(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tr('just now');
  if (d.inMinutes < 60) return trf('{n} min ago', {'n': d.inMinutes});
  if (d.inHours < 48) return trf('{n} h ago', {'n': d.inHours});
  return trf('{n} days ago', {'n': d.inDays});
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

/// "October 2026" in the app language.
String monthLabel(int year, int month) => '${tr(_months[month - 1])} $year';

/// Half-hour of a rain picture in the phone's time zone, e.g. "09:30–10:00 WITA".
String rainTimeLabel(DateTime utc) {
  final a = utc.toLocal(), b = utc.add(const Duration(minutes: 30)).toLocal();
  return '${hhmm(a)}–${hhmm(b)} ${zoneName(a.timeZoneOffset, a.timeZoneName)}';
}

Color kindColor(BuildContext context, DataKind k) {
  final d = Theme.of(context).extension<DataColors>()!;
  return switch (k) {
    DataKind.observation => d.observation,
    DataKind.forecast => d.forecast,
    DataKind.model => d.model,
    DataKind.historical => d.historical,
    DataKind.reference => d.mutedText,
  };
}

/// Icon and analytic colour of a data category (colours keep their meaning: fire, water, vegetation…).
(IconData, Color) categoryStyle(BuildContext context, DataCategory c) {
  final w = WanoColors.of(context);
  return switch (c) {
    DataCategory.fire => (Icons.local_fire_department_outlined, w.fire),
    DataCategory.rainfall => (Icons.water_drop_outlined, w.water),
    DataCategory.flood => (Icons.flood_outlined, w.water),
    DataCategory.geology => (Icons.landslide_outlined, w.terrain),
    DataCategory.permits => (Icons.assignment_outlined, w.neutral),
    DataCategory.vegetation => (Icons.forest_outlined, w.vegetation),
    DataCategory.imagery => (Icons.satellite_alt_outlined, w.neutral),
    DataCategory.drought => (Icons.wb_sunny_outlined, w.caution),
    DataCategory.terrain => (Icons.terrain_outlined, w.terrain),
    DataCategory.weather => (Icons.cloud_outlined, w.info),
    DataCategory.plantation => (Icons.grass_outlined, w.vegetation),
    DataCategory.admin => (Icons.account_balance_outlined, w.neutral),
    DataCategory.company => (Icons.business_outlined, w.neutral),
  };
}

/// Square icon tile in the category colour.
class CategoryIcon extends StatelessWidget {
  const CategoryIcon(this.category, {super.key, this.size = 32});
  final DataCategory category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = categoryStyle(context, category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Tok.rSmall + 2)),
      child: Icon(icon, size: size * 0.56, color: color),
    );
  }
}

/// One line describing a layer's current state. "Empty" and "no data" read differently on purpose.
String resultLine(LayerResult r, DatasetDef d, IntelState s) {
  if (d.type == DataType.raster || d.type == DataType.tiles || govLayer(d.id) != null) {
    return switch (r.status) {
      FetchStatus.idle => tr('Not loaded'),
      FetchStatus.loading => tr('Loading…'),
      FetchStatus.error => trf('No data — {reason}', {'reason': tr(r.message)}),
      _ when d.id == 'chirps' && r.validTime != null => trf('{month} · {what}', {
          'month': monthLabel(r.validTime!.year, r.validTime!.month),
          'what': tr(r.grid?.normal != null ? 'compared with normal' : 'total rainfall'),
        }),
      _ when d.id == 'rain' && r.validTime != null => trf('Rain picture of {time} ({ago}){stale}', {
          'time': rainTimeLabel(r.validTime!),
          'ago': agoText(r.validTime!),
          'stale': r.message.isEmpty ? '' : tr(' · offline copy'),
        }),
      _ when r.validTime != null => trf('Map of the year {year}', {'year': r.validTime!.year}),
      _ => tr('Shown'),
    };
  }
  final when = r.fetchedAt == null ? '' : trf(' · data from {time} ({ago})', {'time': hhmm(r.fetchedAt!), 'ago': ago(r.fetchedAt!)});
  final window = tr(s.window.label);
  return switch (r.status) {
    FetchStatus.idle => tr('Not loaded'),
    FetchStatus.loading => r.features.isEmpty ? tr('Loading…') : trf('Updating… {n} shown', {'n': r.count}),
    FetchStatus.ok => trf('{n} detections · {window}{when}{note}',
        {'n': r.count, 'window': window, 'when': when, 'note': r.message.isEmpty ? '' : ' · ${tr(r.message)}'}),
    FetchStatus.empty => trf('No detections in {area} · {window}{when}', {'area': s.area.name, 'window': window, 'when': when}),
    FetchStatus.error => trf('No data — {reason}', {'reason': tr(r.message)}),
  };
}

/// CHIRPS: month, totals or compared with normal, legend.
class ChirpsControls extends ConsumerWidget {
  const ChirpsControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(intelProvider);
    final ctl = ref.read(intelProvider.notifier);
    final percent = chirpsPercent(s.options);
    final chosen = chirpsMonthOption(s.options);
    final now = DateTime.now();
    final months = [for (var i = 1; i <= kChirpsMonthsBack; i++) monthBefore(now.year, now.month, i)];
    final shown = s.resultOf('chirps').validTime;
    final muted = TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(tr('Month'), style: const TextStyle(fontSize: 12.5)),
        const SizedBox(width: 12),
        Expanded(
          child: DropdownButton<String>(
            isExpanded: true,
            isDense: true,
            value: chosen == null ? '' : '${chosen.$1}-${chosen.$2.toString().padLeft(2, '0')}',
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(shown == null || chosen != null
                    ? tr('Newest published')
                    : trf('Newest published ({month})', {'month': monthLabel(shown.year, shown.month)})),
              ),
              for (final (y, m) in months)
                DropdownMenuItem(value: '$y-${m.toString().padLeft(2, '0')}', child: Text(monthLabel(y, m))),
            ],
            onChanged: (v) => v == null ? null : ctl.setOption('chirps', 'chirps.month', v),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          ButtonSegment(value: false, label: Text(tr('Total (mm)'))),
          ButtonSegment(value: true, label: Text(tr('Compared with normal'))),
        ],
        selected: {percent},
        onSelectionChanged: (v) => ctl.setOption('chirps', 'chirps.mode', v.first ? 'percent' : 'total'),
      ),
      const SizedBox(height: 10),
      _ClassBar(legend: percent ? kChirpsPercentLegend : kChirpsTotalLegend),
      const SizedBox(height: 2),
      Text(
          percent
              ? tr('Percent of the long-term mean for that month: brown = drier than usual, green = wetter.')
              : tr('Millimetres of rain in the month: brown = little rain (dry month), blue = a lot of rain.'),
          style: muted),
      Text(tr('Each square is one CHIRPS pixel of about 5.5 km; squares in the same class have the same colour. '
          'Tap the map to read the exact value at a point.'), style: muted),
      if (percent) Text(tr('The first time, about 2 MB of long-term mean is downloaded for each month.'), style: muted),
    ]);
  }
}

class _ClassBar extends StatelessWidget {
  const _ClassBar({required this.legend});
  final List<(double, String, int)> legend;

  @override
  Widget build(BuildContext context) => Column(children: [
        Row(children: [for (final (_, _, c) in legend) Expanded(child: Container(height: 10, color: Color(c)))]),
        const SizedBox(height: 2),
        Row(children: [
          for (final (_, label, _) in legend)
            Expanded(child: Text(label, style: const TextStyle(fontSize: 10.5), textAlign: TextAlign.center)),
        ]),
        const SizedBox(height: 6),
        // the same classes as a list, so each colour reads as a range
        Wrap(spacing: 10, runSpacing: 3, children: [
          for (var i = 0; i < legend.length; i++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: Color(legend[i].$3), border: Border.all(color: Colors.black26))),
              const SizedBox(width: 4),
              Text(classRange(legend, i), style: const TextStyle(fontSize: 11.5)),
            ]),
        ]),
      ]);
}

/// "50–100 mm" style range of class [i] (the last one open-ended).
String classRange(List<(double, String, int)> legend, int i) {
  final percent = legend.first.$2.contains('%');
  final unit = percent ? '%' : ' mm';
  String f(double v) => v.toStringAsFixed(0);
  if (i == legend.length - 1) return '> ${f(legend[i].$1)}$unit';
  if (i == 0 && percent) return '< ${f(legend[1].$1)}$unit';
  return '${f(legend[i].$1)}–${f(legend[i + 1].$1)}$unit';
}

/// Rain rate colours (mm per hour).
class RainLegend extends StatelessWidget {
  const RainLegend({super.key});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (final (_, c) in kRainLegend) Expanded(child: Container(height: 10, color: Color(c))),
        ]),
        const SizedBox(height: 2),
        Row(children: [
          for (final (v, _) in kRainLegend) Expanded(child: Text(v, style: const TextStyle(fontSize: 11), textAlign: TextAlign.center)),
        ]),
        Text(tr('mm per hour · about 1 = light rain, 5–10 = heavy, 20+ = very heavy'),
            style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]);
}

class LandCoverLegend extends StatelessWidget {
  const LandCoverLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (name, c) in kLandCoverLegend)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(color: Color(c), border: Border.all(color: Colors.black26))),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: tr(name), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                if (kLandCoverMeaning[name] != null)
                  TextSpan(text: ' · ${tr(kLandCoverMeaning[name]!)}', style: TextStyle(fontSize: 12, color: muted)),
              ])),
            ),
          ]),
        ),
      Text(tr('Tap the map to see the class at a point.'), style: TextStyle(fontSize: 11.5, color: muted)),
    ]);
  }
}

/// Flood & water layer classes with what each means, and what no colour means.
class WaterLegend extends StatelessWidget {
  const WaterLegend(this.layer, {super.key});
  final WaterLayer layer;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (name, c) in layer.legend)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(color: Color(c), border: Border.all(color: Colors.black26))),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: tr(name), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                if (layer.meaning[name] != null)
                  TextSpan(text: ' · ${tr(layer.meaning[name]!)}', style: TextStyle(fontSize: 12, color: muted)),
              ])),
            ),
          ]),
        ),
      Text(tr(layer.empty), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text(tr('Tap the map to see the class at a point.'), style: TextStyle(fontSize: 11.5, color: muted)),
    ]);
  }
}

class FireLegend extends StatelessWidget {
  const FireLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 12, runSpacing: 4, children: [
        for (final c in kFireAgeClasses)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: Color(int.parse('FF${c.color.substring(1)}', radix: 16)),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.2),
              ),
            ),
            const SizedBox(width: 4),
            Text(c.label, style: const TextStyle(fontSize: 12)),
          ]),
        Text(tr('· faint = low confidence'), style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]);
}

// ------------------------------------------------------------------ catalogue

/// The intelligence catalogue: search, filters, favourites, area and time window, activation.
Future<void> showIntelCatalog(BuildContext context,
        {required void Function(String basemapId) onBasemap, List<double> Function()? centre}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        builder: (_, sc) => _Catalog(scroll: sc, onBasemap: onBasemap, centre: centre),
      ),
    );

enum _Filter { all, active, favorites }

class _Catalog extends ConsumerStatefulWidget {
  const _Catalog({required this.scroll, required this.onBasemap, this.centre});
  final ScrollController scroll;
  final void Function(String basemapId) onBasemap;
  final List<double> Function()? centre;

  @override
  ConsumerState<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends ConsumerState<_Catalog> {
  final _q = TextEditingController();
  _Filter _filter = _Filter.all;
  final _open = <DataCategory, bool>{}; // categories the user opened or closed by hand

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  bool _isActive(DatasetDef d, IntelState s, String basemap) {
    final b = basemapDatasetFor(d.id);
    return b != null ? b.basemapId == basemap : s.active.contains(d.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(intelProvider);
    final basemap = ref.watch(settingsProvider.select((x) => x.basemap));
    final ctl = ref.read(intelProvider.notifier);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final q = _q.text.trim().toLowerCase();
    final list = allDatasets.where((d) {
      if (_filter == _Filter.active && !_isActive(d, s, basemap)) return false;
      if (_filter == _Filter.favorites && !s.favorites.contains(d.id)) return false;
      if (q.isEmpty) return true;
      return '${d.name} ${tr(d.name)} ${d.provider} ${tr(d.category.label)} ${tr(d.description)}'.toLowerCase().contains(q);
    }).toList();
    final byCat = <DataCategory, List<DatasetDef>>{};
    for (final d in list) {
      (byCat[d.category] ??= []).add(d);
    }
    final activeCount = allDatasets.where((d) => _isActive(d, s, basemap)).length;
    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xl), children: [
      SheetHeader(
        title: tr('Map intelligence'),
        subtitle: tr('Environmental data for your area. Only what you switch on is downloaded.'),
        trailing: activeCount == 0 ? null : Tag(trf('{n} on', {'n': activeCount}), color: scheme.primary, filled: true),
      ),
      // context first: where and over which period the time-based data is read
      Panel(padding: const EdgeInsets.all(Space.m), divided: false, children: [
        DropdownButtonFormField<String>(
          initialValue: s.areaId,
          isDense: true,
          decoration: InputDecoration(labelText: tr('Area'), prefixIcon: Icon(Icons.crop_free, size: 20), isDense: true),
          items: [for (final a in AreaOfInterest.all) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => v == null ? null : ctl.setArea(v),
        ),
        const SizedBox(height: Space.s),
        SegmentedButton<TimeWindow>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [for (final w in TimeWindow.values) ButtonSegment(value: w, label: Text(tr(w.label)))],
          selected: {s.window},
          onSelectionChanged: (v) => ctl.setWindow(v.first),
        ),
        const SizedBox(height: Space.xs),
        Text(tr('The period applies to fire detections. Rainfall and land cover have their own month or year.'),
            style: t.bodySmall?.copyWith(fontSize: 12, color: scheme.onSurfaceVariant)),
      ]),
      const SizedBox(height: Space.m),
      TextField(
        controller: _q,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(prefixIcon: Icon(Icons.search, size: 20), hintText: tr('Search datasets'), isDense: true),
      ),
      const SizedBox(height: Space.s),
      Wrap(spacing: Space.s, children: [
        for (final f in _Filter.values)
          ChoiceChip(
            showCheckmark: false,
            label: Text(tr(switch (f) { _Filter.all => 'All', _Filter.active => 'On map', _Filter.favorites => 'Favourites' })),
            selected: _filter == f,
            onSelected: (_) => setState(() => _filter = f),
          ),
      ]),
      if (list.isEmpty)
        StateMessage(kind: StateKind.empty, title: tr('No dataset matches.'), message: tr('Try another word or the filter "All".')),
      for (final e in byCat.entries) ...() {
        final on = e.value.where((d) => _isActive(d, s, basemap)).length;
        // Open by default when something in it is on the map, or while searching / filtering.
        final byDefault = on > 0 || q.isNotEmpty || _filter != _Filter.all;
        final open = _open[e.key] ?? byDefault;
        return [
          InkWell(
            borderRadius: BorderRadius.circular(Tok.r),
            onTap: () => setState(() => _open[e.key] = !open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, Space.l, 0, Space.s),
              child: Row(children: [
                CategoryIcon(e.key, size: 30),
                const SizedBox(width: Space.m),
                Expanded(child: Text(tr(e.key.label), style: t.titleSmall)),
                if (on > 0) ...[
                  Tag(trf('{n} on', {'n': on}), color: scheme.primary, filled: true),
                  const SizedBox(width: Space.s),
                ],
                Text('${e.value.length}', style: t.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: scheme.onSurfaceVariant),
              ]),
            ),
          ),
          if (open)
            Panel(children: [
              for (final d in e.value)
                _DatasetRow(def: d, active: _isActive(d, s, basemap), onBasemap: widget.onBasemap, centre: widget.centre),
            ]),
        ];
      }(),
      const SizedBox(height: Space.xl),
      Text(tr('More datasets (drought, peatland) are added stage by stage, each only after it works with '
          'real provider data. Your own project layers are under the Layers button.'),
          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
    ]);
  }
}

class _DatasetRow extends ConsumerWidget {
  const _DatasetRow({required this.def, required this.active, required this.onBasemap, this.centre});
  final DatasetDef def;
  final bool active;
  final void Function(String basemapId) onBasemap;
  final List<double> Function()? centre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(intelProvider);
    final ctl = ref.read(intelProvider.notifier);
    final b = basemapDatasetFor(def.id);
    final r = s.resultOf(def.id);
    final scheme = Theme.of(context).colorScheme;
    final fav = s.favorites.contains(def.id);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => showDatasetDetails(context, def, onBasemap: onBasemap),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.xs, Space.m),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr(def.name), style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Tag(tr(def.kind.label), color: kindColor(context, def.kind)),
                  Tag(tr(def.online ? 'Online' : 'Offline')),
                  if (b != null) Tag(tr('Basemap')),
                  if (accountsAvailable && (isMemberFeature(def.id) || (b != null && isMemberFeature(b.basemapId))))
                    Tag(tr('Member')),
                  Text(def.provider.split('(').first.trim(), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ]),
                if (b == null && active && def.id != 'weather') ...[
                  const SizedBox(height: 4),
                  Text(resultLine(r, def, s),
                      style: TextStyle(fontSize: 12, color: r.status == FetchStatus.error ? scheme.error : scheme.onSurfaceVariant)),
                ],
              ]),
            ),
            IconButton(
              tooltip: tr(fav ? 'Remove from favourites' : 'Add to favourites'),
              visualDensity: VisualDensity.compact,
              icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? const Color(0xFFF59F00) : null, size: 20),
              onPressed: () => ctl.toggleFavorite(def.id),
            ),
            if (def.id == 'weather')
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.tonal(
                  onPressed: centre == null
                      ? null
                      : () {
                          final c = centre!();
                          showWeatherSheet(context, lon: c[0], lat: c[1]);
                        },
                  child: Text(tr('Forecast')),
                ),
              )
            else
            Switch(
              value: active,
              onChanged: (v) async {
                final memberOnly = isMemberFeature(def.id) || (b != null && isMemberFeature(b.basemapId));
                if (v && memberOnly && b == null &&
                    !await requireMember(context, ref, 'Fire detections are for members.')) {
                  return;
                }
                if (b != null) {
                  onBasemap(v ? b.basemapId : 'osm');
                } else {
                  ctl.setActive(def.id, v);
                }
              },
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ dataset details

Future<void> showDatasetDetails(BuildContext context, DatasetDef d, {void Function(String basemapId)? onBasemap}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (_, sc) => _Details(def: d, scroll: sc),
      ),
    );

class _Details extends ConsumerWidget {
  const _Details({required this.def, required this.scroll});
  final DatasetDef def;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(intelProvider);
    final ctl = ref.read(intelProvider.notifier);
    final r = s.resultOf(def.id);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final overlay = basemapDatasetFor(def.id) == null;
    Widget row(String k, String v) => MetaRow(k, v);
    return ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xl), children: [
      SheetHeader(title: tr(def.name), subtitle: tr(def.category.label), leading: CategoryIcon(def.category, size: 36)),
      Wrap(spacing: 6, runSpacing: 4, children: [
        Tag(tr(def.kind.label), color: kindColor(context, def.kind)),
        Tag(tr(def.online ? 'Needs internet to refresh' : 'Offline')),
      ]),
      const SizedBox(height: Space.xs),
      Text(tr(def.kind.meaning), style: t.bodySmall?.copyWith(color: kindColor(context, def.kind))),
      const SizedBox(height: Space.m),
      Text(tr(def.description), style: t.bodyMedium),
      if (def.id == 'firms' && s.active.contains('firms') && (r.status == FetchStatus.ok || r.status == FetchStatus.empty))
        FireTrend(result: r, window: s.window),
      if (overlay && s.active.contains(def.id)) ...[
        SectionLabel(
          tr('On the map'),
          trailing: TextButton.icon(
            onPressed: r.status == FetchStatus.loading ? null : () => ctl.refresh(def.id, force: true),
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(tr('Refresh')),
          ),
          padding: const EdgeInsets.fromLTRB(4, Space.m, 0, Space.xs),
        ),
        Panel(
          padding: const EdgeInsets.all(Space.m),
          divided: false,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(resultLine(r, def, s), style: TextStyle(color: r.status == FetchStatus.error ? scheme.error : null)),
              if (def.id == 'firms') ...[const SizedBox(height: 10), const FireLegend()],
              if (def.id == 'rain') ...[const SizedBox(height: 10), const RainLegend()],
              if (def.id == 'chirps') ...[const SizedBox(height: 10), const ChirpsControls()],
              if (def.id == 'landcover') ...[
                const SizedBox(height: 10),
                Row(children: [
                  Text(tr('Year'), style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(width: 12),
                  DropdownButton<int>(
                    value: landCoverYear(s.options),
                    isDense: true,
                    items: [
                      for (var y = kLandCoverLastYear; y >= kLandCoverFirstYear; y--) DropdownMenuItem(value: y, child: Text('$y')),
                    ],
                    onChanged: (y) => y == null ? null : ctl.setOption('landcover', 'landcover.year', '$y'),
                  ),
                ]),
                const SizedBox(height: 8),
                const LandCoverLegend(),
              ],
              if (waterLayer(def.id) case final w?) ...[const SizedBox(height: 10), WaterLegend(w)],
              if (govLayer(def.id) case final g?) ...[
                const SizedBox(height: 10),
                GovLegend(g),
                if (g.labelField != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(tr('Show company names on the map')),
                    subtitle: Text(tr('Also printed on the exported map.')),
                    value: s.options[g.labelsKey] != 'off',
                    onChanged: (v) => ctl.setOption(def.id, g.labelsKey, v ? 'on' : 'off'),
                  ),
              ],
              const SizedBox(height: 6),
              Row(children: [
                Text(tr('Opacity'), style: TextStyle(fontSize: 12.5)),
                Expanded(
                  child: Slider(
                    value: s.opacityOf(def.id),
                    min: 0.2,
                    max: 1,
                    divisions: 8,
                    onChanged: (v) => ctl.setOpacity(def.id, v),
                  ),
                ),
              ]),
              if (rasterOverlays.any((o) => o.$1 == def.id))
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(tr('Draw below my maps')),
                  subtitle: Text(tr('Below your project (WMP) layers and imported files, above PDF maps. Also on the exported map.')),
                  value: rasterBelowMaps(s.options, def.id),
                  onChanged: (v) => ctl.setOption(def.id, belowMapsKey(def.id), v ? 'on' : 'off'),
                ),
              for (final n in r.notes) Text('· ${tr(n)}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              if (r.bytes > 0)
                Text('· ${(r.bytes / 1024).round()} KB ${tr(r.fromCache ? 'from the phone cache' : 'downloaded')}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ]),
          ],
        ),
      ],
      SectionLabel(tr('About the data')),
      Panel(padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s), divided: false, children: [
      row(tr('Provider'), tr(def.provider)),
      row(tr('Licence'), tr(def.license)),
      row(tr('Data type'), tr(switch (def.type) {
        DataType.points => 'Points (vector)',
        DataType.lines => 'Lines (vector)',
        DataType.polygons => 'Polygons (vector)',
        DataType.raster => 'Raster',
        DataType.tiles => 'Map tiles',
      })),
      row(tr('Coverage'), tr(def.coverage)),
      row(tr('Resolution'), tr(def.resolution)),
      row(tr('Period'), tr(def.period)),
      row(tr('Updates'), tr(def.updateFrequency)),
      if (r.fetchedAt != null) row(tr('Last download'), '${hhmm(r.fetchedAt!)} (${agoText(r.fetchedAt!)})'),
      ]),
      SectionLabel(tr('Limitations')),
      Panel(padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m), divided: false, children: [
        for (final l in def.limitations)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 7, right: Space.s), child: Icon(Icons.circle, size: 5, color: scheme.onSurfaceVariant)),
              Expanded(child: Text(tr(l), style: t.bodySmall)),
            ]),
          ),
      ]),
      if (def.sourceUrl.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(def.sourceUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(tr('Provider page')),
          ),
        ),
    ]);
  }
}

/// Fire detections per day over the time window, and by confidence (analysis.dart does the counting).
class FireTrend extends StatelessWidget {
  const FireTrend({super.key, required this.result, required this.window});
  final LayerResult result;
  final TimeWindow window;

  @override
  Widget build(BuildContext context) {
    final w = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    final days = dailyCounts(result.features, window.duration, DateTime.now());
    final conf = confidenceCounts(result.features);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(tr('Detections per day')),
      Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
        Row(children: [
          Expanded(child: StatValue(value: '${result.count}', caption: trf('detections · {window}', {'window': tr(window.label)}), color: w.fire)),
          Expanded(child: StatValue(value: '${conf['high'] ?? 0}', caption: tr('high confidence'))),
          Expanded(child: StatValue(value: '${conf['low'] ?? 0}', caption: tr('low confidence'))),
        ]),
        const SizedBox(height: Space.l),
        MiniBarChart(
          values: [for (final d in days) d.count],
          labels: [for (final d in days) '${d.day.day}/${d.day.month}'],
          color: w.fire,
        ),
        const SizedBox(height: Space.s),
        Text(tr('Local date of the satellite pass. The first and last day are partly outside the period, so they hold fewer passes.'),
            style: t.bodySmall?.copyWith(fontSize: 12, color: w.muted)),
      ]),
    ]);
  }
}

// ------------------------------------------------------------------ fire detection inspection

Future<void> showFireDetection(BuildContext context, Map<String, Object?> props, List<double> lonLat, {required bool dms}) {
  final ms = (props['ms'] as num?)?.toInt();
  final t = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  final wib = t?.add(const Duration(hours: 7));
  String two(int v) => v.toString().padLeft(2, '0');
  String stamp(DateTime d, String zone) => '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)} $zone';
  final scan = (props['scan'] as num?)?.toDouble(), track = (props['track'] as num?)?.toDouble();
  final conf = '${props['conf']}';
  final coord = '${formatCoord(lonLat[1], true, dms)}, ${formatCoord(lonLat[0], false, dms)}';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) {
      final scheme = Theme.of(c).colorScheme;
      final data = Theme.of(c).extension<DataColors>()!;
      Widget row(String k, String v) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, child: Text(k, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant))),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5))),
            ]),
          );
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.local_fire_department, color: data.observation),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('Fire detection (hotspot)'), style: Theme.of(c).textTheme.titleLarge)),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            Tag('Observation', color: data.observation),
            Tag('Confidence: $conf', color: conf == 'high' ? data.observation : (conf == 'low' ? data.mutedText : null)),
          ]),
          const SizedBox(height: 8),
          Text(tr('A satellite saw a hot spot in this pixel. It is not a confirmed fire — check on the ground or with '
              'other sources before acting.'),
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 10),
          row('Satellite', '${props['src']}${'${props['sat']}'.isEmpty ? '' : ' (${props['sat']})'}'),
          if (t != null) row('Overpass', '${stamp(wib!, 'WIB')}\n${stamp(t, 'UTC')} · ${ago(t)}'),
          row('Confidence', '$conf (provider value: ${props['conf_raw']})'),
          if (props['frp'] != null) row('Fire radiative power', '${props['frp']} MW'),
          if (props['bt'] != null) row('Brightness temp.', '${props['bt']} K'),
          if (scan != null && track != null)
            row('Pixel size', '${(scan * 1000).round()} × ${(track * 1000).round()} m — the fire can be anywhere in this pixel'),
          row('Day / night', switch ('${props['dn']}') { 'D' => 'Day', 'N' => 'Night', _ => '—' }),
          row('Pixel centre', coord),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: '${lonLat[1].toStringAsFixed(5)}, ${lonLat[0].toStringAsFixed(5)}'));
                Navigator.pop(c);
              },
              icon: const Icon(Icons.copy, size: 18),
              label: Text(tr('Copy coordinates')),
            ),
          ]),
          const SizedBox(height: 8),
          Text(tr('Source: NASA FIRMS (LANCE/EOSDIS), near real time.'), style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
        ]),
      );
    },
  );
}

/// Legend of a government thematic map, from the classes the app draws or the provider's own colours.
class GovLegend extends StatelessWidget {
  const GovLegend(this.layer, {super.key});
  final GovLayer layer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (label, color) in layer.legend)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Container(
              width: 18,
              height: 12,
              decoration: BoxDecoration(
                color: layer.outline ? null : Color(color),
                border: Border.all(color: layer.outline ? Color(color) : scheme.outlineVariant, width: layer.outline ? 2 : 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(label), style: const TextStyle(fontSize: 12.5))),
          ]),
        ),
      const SizedBox(height: 4),
      Text(tr(layer.attribution), style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
      if (layer.minZoom > 0)
        Text(tr('Zoom in to see this layer; the provider draws it only at closer zoom.'),
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
    ]);
  }
}
