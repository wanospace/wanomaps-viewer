/// UI for "Hotspots near my blocks": the card in the fire layer details and the full block list.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/theme.dart';
import '../map/map_target.dart';
import 'intel_controller.dart';
import 'intel_sheets.dart' show ago;
import 'proximity.dart';
import 'proximity_controller.dart';

String _km(double km) => km < 1 ? '${(km * 1000).round()} m' : '${km % 1 == 0 ? km.toInt() : km} km';

String proximitySummary(ProximityState s) {
  final r = s.report;
  if (r == null) return '';
  if (r.total == 0) return 'No detection inside or within ${_km(s.bufferKm)} of your blocks';
  final parts = [
    if (r.inside > 0) '${r.inside} inside blocks',
    if (r.near > 0) '${r.near} within ${_km(s.bufferKm)}',
  ];
  return '${parts.join(' · ')} (${r.hits.length} block${r.hits.length == 1 ? '' : 's'})';
}

void _showOnMap(BuildContext context, WidgetRef ref, AreaFeature a) {
  ref.read(mapTargetProvider.notifier).state = MapTarget.geometry(a.geometry);
  Navigator.of(context).popUntil((r) => r.isFirst);
}

class ProximityCard extends ConsumerWidget {
  const ProximityCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(proximityProvider);
    final ctl = ref.read(proximityProvider.notifier);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final data = Theme.of(context).extension<DataColors>()!;
    final muted = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    Widget body;
    if (s.projectUid == null) {
      body = Text('Open a project with block boundaries to count hotspots per block, estate or afdeling.', style: muted);
    } else if (s.candidates.isEmpty) {
      body = Text('This project has no polygon layer to use as blocks.', style: muted);
    } else {
      final r = s.report;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (s.loading)
          const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: LinearProgressIndicator())
        else if (s.error.isNotEmpty)
          Text(s.error, style: TextStyle(color: scheme.error))
        else if (!s.enabled)
          Text('Choose the layer(s) with your blocks below.', style: muted)
        else if (r != null)
          Text(proximitySummary(s),
              style: TextStyle(fontWeight: FontWeight.w600, color: r.inside > 0 ? data.warning : null))
        else
          Text('Waiting for fire data — nothing to compare yet.', style: muted),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: [
          for (final km in kProximityDistances)
            ChoiceChip(
              label: Text(_km(km)),
              selected: s.bufferKm == km,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => ctl.setBuffer(km),
            ),
        ]),
        if (r != null && r.hits.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final h in r.hits.take(5)) _HitTile(h),
          if (r.hits.length > 5)
            TextButton(onPressed: () => showProximityReport(context), child: Text('All ${r.hits.length} blocks')),
        ],
        const Divider(height: 20),
        Text('Block layers', style: t.labelLarge),
        for (final c in s.candidates) _LayerRow(c, s.layers[c.layer.uid]),
        const SizedBox(height: 4),
        Text('Counts use the detection\'s pixel centre (375 m VIIRS / 1 km MODIS pixels). "Inside" is not a '
            'confirmed fire in the block — check in the field.', style: muted),
      ]);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Near my blocks', style: t.titleSmall),
          const SizedBox(height: 4),
          body,
        ]),
      ),
    );
  }
}

class _LayerRow extends ConsumerWidget {
  const _LayerRow(this.c, this.cfg);
  final BlockLayerCandidate c;
  final BlockLayerConfig? cfg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(proximityProvider.notifier);
    final on = cfg != null;
    final fields = c.textFields;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: on,
        title: Text(c.layer.name),
        subtitle: Text('${c.layer.featureCount ?? '?'} polygons'),
        onChanged: (v) => ctl.setLayer(c.layer.uid, v ?? false),
      ),
      if (on && fields.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 40, bottom: 6),
          child: Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _FieldPick(
              label: 'Name',
              value: fields.contains(cfg!.nameField) ? cfg!.nameField : null,
              fields: fields,
              onChanged: (v) => ctl.setFields(c.layer.uid, nameField: v!, groupField: cfg!.groupField),
            ),
            _FieldPick(
              label: 'Group',
              value: fields.contains(cfg!.groupField) ? cfg!.groupField : null,
              fields: fields,
              optional: true,
              onChanged: (v) => ctl.setFields(c.layer.uid, nameField: cfg!.nameField, groupField: v),
            ),
          ]),
        ),
    ]);
  }
}

class _FieldPick extends StatelessWidget {
  const _FieldPick({required this.label, required this.value, required this.fields, required this.onChanged, this.optional = false});
  final String label;
  final String? value;
  final List<String> fields;
  final ValueChanged<String?> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$label ', style: const TextStyle(fontSize: 12.5)),
        DropdownButton<String?>(
          value: value,
          isDense: true,
          style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface),
          hint: const Text('—'),
          items: [
            if (optional) const DropdownMenuItem<String?>(value: null, child: Text('none')),
            for (final f in fields) DropdownMenuItem<String?>(value: f, child: Text(f)),
          ],
          onChanged: (v) {
            if (v != null || optional) onChanged(v);
          },
        ),
      ]);
}

class _HitTile extends ConsumerWidget {
  const _HitTile(this.h);
  final AreaHits h;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = Theme.of(context).extension<DataColors>()!;
    final newest = h.newestMs == 0 ? null : DateTime.fromMillisecondsSinceEpoch(h.newestMs, isUtc: true);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: (h.inside > 0 ? data.warning : data.mutedText).withValues(alpha: 0.18),
        child: Text('${h.inside + h.near}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: h.inside > 0 ? data.warning : null)),
      ),
      title: Text(h.area.label, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text([
        if (h.inside > 0) '${h.inside} inside',
        if (h.near > 0) '${h.near} nearby (closest ${formatNearDistance(h.nearest)})',
        h.area.layerName,
        if (newest != null) 'latest ${ago(newest)}',
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _showOnMap(context, ref, h.area),
    );
  }
}

Future<void> showProximityReport(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, sc) => Consumer(builder: (c, ref, _) {
          final s = ref.watch(proximityProvider);
          final w = ref.watch(intelProvider).window;
          final r = s.report;
          return ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text('Hotspots near my blocks', style: Theme.of(c).textTheme.titleLarge),
            Text('Last ${w.label} · ${proximitySummary(s)}'),
            const SizedBox(height: 8),
            if (r != null) for (final h in r.hits) _HitTile(h),
          ]);
        }),
      ),
    );
