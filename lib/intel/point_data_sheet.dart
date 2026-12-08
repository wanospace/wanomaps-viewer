/// "Data layers at this point": what the switched-on raster layers (monthly rainfall, land cover,
/// rain now) say under the finger. Shown on its own when nothing drawn was tapped, and on top of the
/// feature attributes when a project or imported feature was tapped too, so neither hides the other.
library;

import '../app/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import 'connectors/gov_maps.dart';
import 'connectors/landcover.dart';
import 'connectors/water.dart';
import 'dataset.dart';
import 'intel_controller.dart';
import 'intel_sheets.dart' show monthLabel, rainTimeLabel, agoText;
import 'point_reading.dart';

/// Raster layers that can be read at a point and are on the map now.
List<String> readableLayersOn(IntelState s) => [
      if (s.active.contains('chirps') && s.resultOf('chirps').grid != null && s.resultOf('chirps').validTime != null) 'chirps',
      if (s.active.contains('landcover') && s.resultOf('landcover').tiles != null) 'landcover',
      if (s.active.contains('rain') && s.resultOf('rain').tiles != null) 'rain',
      for (final w in waterLayers)
        if (s.active.contains(w.id) && s.resultOf(w.id).tiles != null) w.id,
      for (final g in govLayers)
        if (s.active.contains(g.id) && s.resultOf(g.id).tiles != null) g.id,
    ];

/// Bottom sheet with only the point readings (nothing drawn was tapped).
Future<void> showPointData(BuildContext context, {required List<double> lonLat, required double zoom}) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: PointDataCard(lonLat: lonLat, zoom: zoom, framed: false),
        ),
      ),
    );

class PointDataCard extends ConsumerWidget {
  const PointDataCard({super.key, required this.lonLat, required this.zoom, this.framed = true});
  final List<double> lonLat;
  final double zoom;
  final bool framed; // in a card above feature attributes; plain when it is the whole sheet

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(intelProvider);
    final ids = readableLayersOn(s);
    if (ids.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Data layers at this point'), style: framed ? t.titleSmall : t.titleLarge),
      Text('${lonLat[1].toStringAsFixed(4)}, ${lonLat[0].toStringAsFixed(4)}', style: TextStyle(fontSize: 12, color: muted)),
      const SizedBox(height: 6),
      for (final id in ids)
        switch (id) {
          'chirps' => _ChirpsRow(r: s.resultOf('chirps'), lonLat: lonLat),
          'landcover' => _AsyncRow(
              key: ValueKey('lc${landCoverYear(s.options)}$lonLat'),
              icon: Icons.forest_outlined,
              title: trf('Land cover {year}', {'year': landCoverYear(s.options)}),
              tag: tr('Model'),
              read: () => landCoverAt(lonLat[0], lonLat[1], landCoverYear(s.options), zoom),
              explain: (r) => r.noData ? null : kLandCoverMeaning[r.label],
              footer: tr('10 m pixel, Sentinel-2 (Impact Observatory, Microsoft, Esri).'),
            ),
          _ when waterLayer(id) != null => _waterRow(waterLayer(id)!),
          _ when govLayer(id) != null => _GovRow(key: ValueKey('$id$lonLat'), layer: govLayer(id)!, lonLat: lonLat, zoom: zoom),
          _ => _AsyncRow(
              key: ValueKey('rain${s.resultOf('rain').tiles}$lonLat'),
              icon: Icons.water_drop_outlined,
              title: tr('Rain now (satellite)'),
              tag: tr('Observation'),
              read: () => rainAt(lonLat[0], lonLat[1], s.resultOf('rain').tiles!),
              explain: (r) => r.value == null ? null : rainWords(r.value!),
              footer: s.resultOf('rain').validTime == null
                  ? tr('NASA IMERG, about 10 km pixel.')
                  : trf('Half-hour {time} ({ago}). NASA IMERG satellite estimate, about 10 km pixel — not a rain gauge.', {
                      'time': rainTimeLabel(s.resultOf('rain').validTime!),
                      'ago': agoText(s.resultOf('rain').validTime!),
                    }),
            ),
        },
    ]);
    if (!framed) return body;
    return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(12), child: body));
  }
}

extension on PointDataCard {
  /// A flood & water layer: the provider class under the finger, with the exact value where it has one.
  Widget _waterRow(WaterLayer w) => _AsyncRow(
        key: ValueKey('${w.id}$lonLat'),
        icon: Icons.flood_outlined,
        title: tr(w.def.name),
        tag: w.def.kind == DataKind.model ? tr('Model') : tr('Historical'),
        read: () => waterAt(w, lonLat[0], lonLat[1], zoom),
        explain: (r) {
          if (r.noData) return null;
          final v = r.value?.round();
          final exact = switch (w.id) {
            'gsw-occurrence' when v != null => trf('Water in {p}% of clear satellite views, 1984–2021.', {'p': v}),
            'gsw-seasonality' when v != null => trf('Water {n} of 12 months in 2021.', {'n': v}),
            _ => null,
          };
          return [?exact, if (w.meaning[r.label] case final m?) tr(m)].join(' ');
        },
        footer: tr(w.attribution),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, required this.tag, required this.child});
  final IconData icon;
  final String title, tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = Theme.of(context).extension<DataColors>()!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: const Color(0xFF1565C0)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Tag(tag, color: tag == tr('Model') ? data.model : (tag == tr('Reference') || tag == tr('Historical') ? data.historical : data.observation)),
            ]),
            const SizedBox(height: 2),
            child,
          ]),
        ),
      ]),
    );
  }
}

Widget _swatch(int? c) => c == null
    ? const SizedBox.shrink()
    : Container(
        width: 12,
        height: 12,
        margin: const EdgeInsets.only(right: 6),
        decoration: BoxDecoration(color: Color(c), border: Border.all(color: Colors.black26)));

class _ChirpsRow extends StatelessWidget {
  const _ChirpsRow({required this.r, required this.lonLat});
  final LayerResult r;
  final List<double> lonLat;

  @override
  Widget build(BuildContext context) {
    final g = r.grid!, vt = r.validTime!;
    final v = g.valueAt(lonLat[0], lonLat[1]);
    final n = g.normalAt(lonLat[0], lonLat[1]);
    final muted = TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return _Row(
      icon: Icons.calendar_month_outlined,
      title: trf('Rainfall {month}', {'month': monthLabel(vt.year, vt.month)}),
      tag: tr('Observation'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (v == null)
          Text(tr('No data here (sea, lake or outside the area read).'))
        else ...[
          Text(trf('{mm} mm in the month', {'mm': v.toStringAsFixed(0)}), style: const TextStyle(fontSize: 15)),
          if (n != null && n > 0)
            Text(trf('Normal for this month: {n} mm — {p}% of normal', {
              'n': n.toStringAsFixed(0),
              'p': (v / n * 100).toStringAsFixed(0),
            })),
        ],
        Text(tr('CHIRPS v3 (Climate Hazards Center, UCSB), pixel about 5.5 km.'), style: muted),
      ]),
    );
  }
}

class _AsyncRow extends StatefulWidget {
  const _AsyncRow({
    super.key,
    required this.icon,
    required this.title,
    required this.tag,
    required this.read,
    required this.explain,
    required this.footer,
  });
  final IconData icon;
  final String title, tag, footer;
  final Future<PointReading> Function() read;
  final String? Function(PointReading) explain;

  @override
  State<_AsyncRow> createState() => _AsyncRowState();
}

class _AsyncRowState extends State<_AsyncRow> {
  late final Future<PointReading> _f = widget.read();

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return _Row(
      icon: widget.icon,
      title: widget.title,
      tag: widget.tag,
      child: FutureBuilder<PointReading>(
        future: _f,
        builder: (_, snap) {
          final Widget value;
          if (snap.connectionState != ConnectionState.done) {
            value = Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Text(tr('Reading…')),
            ]);
          } else if (snap.hasError || snap.data == null) {
            value = Text(tr('Could not read the value here (no connection?).'),
                style: TextStyle(color: Theme.of(context).colorScheme.error));
          } else {
            final r = snap.data!;
            final more = widget.explain(r);
            value = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _swatch(r.color),
                Flexible(child: Text(tr(r.label), style: TextStyle(fontSize: 15, color: r.noData ? Theme.of(context).colorScheme.onSurfaceVariant : null))),
              ]),
              if (more != null) Text(tr(more), style: const TextStyle(fontSize: 12.5)),
            ]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [value, Text(widget.footer, style: muted)]);
        },
      ),
    );
  }
}

/// A government thematic map: the official record(s) under the point, as the service returns them.
class _GovRow extends StatefulWidget {
  const _GovRow({super.key, required this.layer, required this.lonLat, required this.zoom});
  final GovLayer layer;
  final List<double> lonLat;
  final double zoom;

  @override
  State<_GovRow> createState() => _GovRowState();
}

class _GovRowState extends State<_GovRow> {
  late final _f = govIdentify(widget.layer, widget.lonLat[0], widget.lonLat[1], widget.zoom);

  @override
  Widget build(BuildContext context) {
    final l = widget.layer;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    return _Row(
      icon: switch (l.def.category) {
        DataCategory.geology => Icons.water_outlined,
        DataCategory.flood => Icons.flood_outlined,
        _ => Icons.assignment_outlined,
      },
      title: tr(l.def.name),
      tag: l.def.kind == DataKind.model ? tr('Model') : tr('Reference'),
      child: FutureBuilder<List<List<(String, String)>>>(
        future: _f,
        builder: (_, snap) {
          final Widget value;
          if (snap.connectionState != ConnectionState.done) {
            value = Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Text(tr('Reading…')),
            ]);
          } else if (snap.hasError) {
            value = Text(tr('Could not read the value here (no connection?).'), style: TextStyle(color: scheme.error));
          } else if (snap.data!.isEmpty) {
            value = Text(tr('Nothing of this layer here (or not mapped here).'), style: TextStyle(color: scheme.onSurfaceVariant));
          } else {
            value = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, rows) in snap.data!.indexed) ...[
                if (i > 0) const Divider(height: 10),
                for (final (k, v) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 118, child: Text(tr(k), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
                      Expanded(child: SelectableText(v, style: const TextStyle(fontSize: 13))),
                    ]),
                  ),
              ],
            ]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [value, Text(tr(l.attribution), style: muted)]);
        },
      ),
    );
  }
}
