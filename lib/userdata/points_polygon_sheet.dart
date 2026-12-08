import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../geo/geodesy.dart';
import '../geo/points_polygon.dart';
import 'annotation.dart';
import 'export.dart' show exportDay;

/// Pick field points (markers) by date or one by one and turn them into a polygon draft.
/// Points far from the others are left out (see [polygonFromPoints]) and listed, so nothing is
/// dropped silently. Returns null when cancelled.
Future<Annotation?> showPolygonFromPoints(BuildContext context, List<Annotation> annotations) {
  final points = [for (final a in annotations) if (a.geometryType == 'Point') a]..sort((a, b) => a.created.compareTo(b.created));
  if (points.length < 3) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Add at least 3 markers first.'))));
    return Future.value();
  }
  return showModalBottomSheet<Annotation>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PointsPolygonSheet(points: points),
  );
}

class _PointsPolygonSheet extends StatefulWidget {
  const _PointsPolygonSheet({required this.points});
  final List<Annotation> points; // oldest first

  @override
  State<_PointsPolygonSheet> createState() => _PointsPolygonSheetState();
}

class _PointsPolygonSheetState extends State<_PointsPolygonSheet> {
  late final days = {for (final p in widget.points) exportDay(p.created)!}.toList()..sort((a, b) => b.compareTo(a));
  late DateTime? _day = days.first; // newest day first: usually "the points I checked today"
  final _off = <String>{}; // unticked by hand
  bool _byTime = false;
  double _k = 3;

  List<Annotation> get _onDay => [for (final p in widget.points) if (_day == null || exportDay(p.created) == _day) p];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final chosen = [for (final p in _onDay) if (!_off.contains(p.id)) p];
    final r = polygonFromPoints([for (final p in chosen) p.point], k: _k, byTime: _byTime);
    final out = {for (final i in r?.excluded ?? const <int>[]) chosen[i].id};
    String date(DateTime d) => '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, sc) => Column(children: [
        Expanded(
          child: ListView(controller: sc, padding: const EdgeInsets.symmetric(horizontal: Space.l), children: [
            SheetHeader(title: tr('Polygon from points'), subtitle: tr('Corners checked in the field become one area')),
            DropdownButtonFormField<DateTime?>(
              initialValue: _day,
              decoration: InputDecoration(labelText: tr('Points of'), prefixIcon: const Icon(Icons.event_outlined)),
              items: [
                for (final d in days) DropdownMenuItem(value: d, child: Text(date(d))),
                DropdownMenuItem(value: null, child: Text(tr('All dates'))),
              ],
              onChanged: (d) => setState(() => _day = d),
            ),
            const SizedBox(height: Space.m),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.crop_square), label: Text(tr('Outline'))),
                ButtonSegment(value: true, icon: const Icon(Icons.schedule), label: Text(tr('Capture order'))),
              ],
              selected: {_byTime},
              onSelectionChanged: (s) => setState(() => _byTime = s.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                _byTime ? tr('Joins the points in the order they were marked: for walked boundaries with inward corners.') : tr('The outer outline around the points: best for boxes and simple blocks.'),
                style: t.bodySmall,
              ),
            ),
            const SizedBox(height: Space.m),
            Text(trf('Leave out points farther than {k}× the typical distance from the centre', {'k': _k.toStringAsFixed(1)}), style: t.bodyMedium),
            Slider(value: _k, min: 1.5, max: 6, divisions: 9, label: '${_k.toStringAsFixed(1)}×', onChanged: (v) => setState(() => _k = v)),
            SectionLabel(tr('Points'), trailing: Tag('${chosen.length - out.length}/${_onDay.length}')),
            for (final p in _onDay)
              CheckboxListTile(
                dense: true,
                value: !_off.contains(p.id),
                onChanged: (v) => setState(() => v! ? _off.remove(p.id) : _off.add(p.id)),
                secondary: Icon(out.contains(p.id) ? Icons.block : Icons.place_outlined, size: 20,
                    color: out.contains(p.id) ? Theme.of(context).colorScheme.error : null),
                title: Text(p.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(out.contains(p.id)
                    ? tr('Left out: too far from the other points')
                    : '${p.point[1].toStringAsFixed(6)}, ${p.point[0].toStringAsFixed(6)}'),
              ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                r == null
                    ? tr('Need at least 3 points that are not on one straight line.')
                    : trf('{n} corners · {area} · {out} point(s) left out', {'n': r.ring.length, 'area': formatArea(ringArea(r.ring)), 'out': out.length}),
                style: t.titleSmall,
              ),
              const SizedBox(height: Space.s),
              FilledButton.icon(
                icon: const Icon(Icons.pentagon_outlined),
                label: Text(tr('Create polygon')),
                onPressed: r == null
                    ? null
                    : () => Navigator.pop(
                          context,
                          Annotation(
                            id: newId(),
                            kind: AnnotationKind.drawing,
                            geometryType: 'Polygon',
                            coordinates: r.ring,
                            color: '#E53935',
                            symbol: 'circle',
                            notes: 'From ${r.ring.length} field points${_day == null ? '' : ' of ${date(_day!)}'}',
                          ),
                        ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
