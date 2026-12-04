import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../app/ui.dart';
import '../geo/elevation.dart';
import '../geo/geodesy.dart';
import 'analysis.dart';
import 'dataset.dart';
import 'intel_controller.dart';
import 'intel_sheets.dart' show agoText, hhmm, kindColor, monthLabel;

/// Environmental report for one polygon (a WMP feature or a drawn polygon): fire detections in and
/// around it, the month's rainfall over it, and its terrain. Every figure names its source and time;
/// data that is not loaded is said so, never shown as 0. Calculations are in analysis.dart.
Future<void> showAreaReport(BuildContext context, {required String name, required String type, required Object? coordinates}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        builder: (_, sc) => _AreaReport(name: name, type: type, coords: coordinates, scroll: sc),
      ),
    );

typedef _Stats = (FireExposure?, GridStats?);

/// Top level for `compute`: only the geometry, the points and the grid are sent to the isolate.
_Stats _compute((String, Object?, List<Map<String, Object?>>?, RasterGrid?) a) => (
      a.$3 == null ? null : fireExposure(a.$1, a.$2, a.$3!),
      a.$4 == null ? null : gridStats(a.$1, a.$2, a.$4!),
    );

const _slopeStep = 60.0; // metres to the east / north for the slope (about 2 DEM pixels)

Future<TerrainStats?> _terrain(String type, Object? coords) async {
  final dir = await getApplicationCacheDirectory();
  final dem = DemSampler('${dir.path}/dem');
  final samples = <(double?, double?, double?)>[];
  for (final p in samplePoints(type, coords, max: 36)) {
    final e = offsetMetres(p, _slopeStep, 0), n = offsetMetres(p, 0, _slopeStep);
    samples.add((await dem.heightAt(p[0], p[1]), await dem.heightAt(e[0], e[1]), await dem.heightAt(n[0], n[1])));
  }
  return terrainStats(samples, _slopeStep);
}

class _AreaReport extends ConsumerStatefulWidget {
  const _AreaReport({required this.name, required this.type, required this.coords, required this.scroll});
  final String name, type;
  final Object? coords;
  final ScrollController scroll;

  @override
  ConsumerState<_AreaReport> createState() => _AreaReportState();
}

class _AreaReportState extends ConsumerState<_AreaReport> {
  late final IntelState _s = ref.read(intelProvider);
  late final LayerResult _fire = _s.resultOf('firms');
  late final LayerResult _rain = _s.resultOf('chirps');
  late final Future<_Stats> _stats = compute(_compute, (
    widget.type,
    widget.coords,
    _fire.status == FetchStatus.ok || _fire.status == FetchStatus.empty ? _fire.features : null,
    _rain.grid,
  ));
  late Future<TerrainStats?> _dem = _terrain(widget.type, widget.coords);

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    final m = polygonMeasure(widget.type, widget.coords);
    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xxl), children: [
      SheetHeader(
        title: tr('Area report'),
        subtitle: widget.name,
        leading: Icon(Icons.insights_outlined, color: c.accent),
      ),
      Text(tr('Computed on this phone from the data listed under each figure. The same data gives the same numbers.'),
          style: t.bodySmall?.copyWith(color: c.muted)),
      if (m != null) ...[
        SectionLabel(tr('Area')),
        Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
          Row(children: [
            Expanded(flex: 3, child: StatValue(value: formatArea(m.area), caption: tr('Area (ellipsoid)'))),
            Expanded(flex: 2, child: StatValue(value: formatDistance(m.perimeter), caption: tr('Perimeter'))),
          ]),
        ]),
      ],
      FutureBuilder<_Stats>(
        future: _stats,
        builder: (context, snap) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _fireSection(context, snap),
          _rainSection(context, snap),
        ]),
      ),
      _section(context, tr('Terrain'), DataKind.reference),
      FutureBuilder<TerrainStats?>(
        future: _dem,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
              StateMessage(kind: StateKind.loading, compact: true, title: tr('Reading the elevation model…')),
            ]);
          }
          final s = snap.data;
          if (snap.hasError || s == null) {
            return Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
              StateMessage(
                kind: StateKind.offline,
                compact: true,
                title: tr('No elevation data'),
                message: tr('The elevation tiles could not be downloaded and are not on this phone yet.'),
                action: TextButton(onPressed: () => setState(() => _dem = _terrain(widget.type, widget.coords)), child: Text(tr('Try again'))),
              ),
            ]);
          }
          return Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
            Row(children: [
              Expanded(child: StatValue(value: s.min.round().toString(), unit: 'm', caption: tr('Lowest'))),
              Expanded(child: StatValue(value: s.mean.round().toString(), unit: 'm', caption: tr('Mean'))),
              Expanded(child: StatValue(value: s.max.round().toString(), unit: 'm', caption: tr('Highest'))),
            ]),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(
                child: StatValue(
                    value: s.meanSlope.isNaN ? '–' : s.meanSlope.toStringAsFixed(1), unit: '°', caption: tr('Mean slope'))),
              Expanded(
                child: StatValue(value: s.maxSlope.isNaN ? '–' : s.maxSlope.toStringAsFixed(1), unit: '°', caption: tr('Steepest sample'))),
              const Spacer(),
            ]),
            const SizedBox(height: Space.m),
            _source(context, trf('Terrain Tiles (SRTM, ~30 m) · {n} sample points · static model', {'n': s.samples})),
            _source(context, tr('In forest and plantations the model measures the top of the canopy, not the ground.')),
          ]);
        },
      ),
      const SizedBox(height: Space.l),
      Text(tr('Flood risk, vegetation index (NDVI) and land-cover shares are not part of this report: no verified dataset '
          'with values is available in the app yet.'), style: t.bodySmall?.copyWith(color: c.muted)),
    ]);
  }

  Widget _section(BuildContext context, String title, DataKind kind) => SectionLabel(
        title,
        trailing: Tag(tr(kind.label), color: kindColor(context, kind)),
      );

  Widget _source(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12, color: WanoColors.of(context).muted)),
      );

  Widget _notLoaded(BuildContext context, String title, String message, {bool error = false}) =>
      Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
        StateMessage(kind: error ? StateKind.error : StateKind.empty, compact: true, title: title, message: message),
      ]);

  Widget _fireSection(BuildContext context, AsyncSnapshot<_Stats> snap) {
    final c = WanoColors.of(context);
    final head = _section(context, tr('Fire detections'), DataKind.observation);
    if (_fire.status == FetchStatus.error) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        _notLoaded(context, tr('No fire data'), tr(_fire.message), error: true),
      ]);
    }
    if (_fire.status != FetchStatus.ok && _fire.status != FetchStatus.empty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        _notLoaded(context, tr('Fire detections are not loaded'),
            tr('Switch on "Active fire detections" in Map intelligence, then open this report again.')),
      ]);
    }
    final e = snap.data?.$1;
    final when = _fire.fetchedAt == null ? '' : trf(' · data from {time} ({ago})', {'time': hhmm(_fire.fetchedAt!), 'ago': agoText(_fire.fetchedAt!)});
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
        if (e == null)
          StateMessage(kind: StateKind.loading, compact: true, title: tr('Counting detections…'))
        else ...[
          Row(children: [
            Expanded(child: StatValue(value: '${e.inside}', caption: tr('Inside'), color: e.inside > 0 ? c.fire : null)),
            Expanded(
                child: StatValue(
                    value: '${e.within1km}', caption: tr('Within 1 km'), missing: e.distancesSkipped ? tr('too large to measure') : null)),
            Expanded(
                child: StatValue(
                    value: '${e.within5km}', caption: tr('Within 5 km'), missing: e.distancesSkipped ? tr('too large to measure') : null)),
          ]),
          const SizedBox(height: Space.m),
          Text(
              e.nearestM == null
                  ? tr('No detection within 5 km in this period.')
                  : e.nearestM == 0
                      ? tr('At least one detection lies inside the area.')
                      : trf('Nearest detection: {d} from the boundary.', {'d': formatDistance(e.nearestM!)}),
              style: Theme.of(context).textTheme.bodyMedium),
          if (_fire.fromCache && _fire.message.isNotEmpty) _source(context, tr(_fire.message)),
        ],
        const SizedBox(height: Space.s),
        _source(context, trf('NASA FIRMS (VIIRS, MODIS) · {window}{when}', {'window': tr(_s.window.label), 'when': when})),
        _source(context, tr('Satellite heat detections, not confirmed fires. Counts include every satellite pass.')),
      ]),
    ]);
  }

  Widget _rainSection(BuildContext context, AsyncSnapshot<_Stats> snap) {
    final head = _section(context, tr('Rainfall'), DataKind.observation);
    if (_rain.status == FetchStatus.error) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        _notLoaded(context, tr('No rainfall data'), tr(_rain.message), error: true),
      ]);
    }
    if (_rain.grid == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        _notLoaded(context, tr('Monthly rainfall is not loaded'),
            tr('Switch on "Rainfall per month (CHIRPS)" in Map intelligence, then open this report again.')),
      ]);
    }
    final g = snap.data?.$2;
    final month = _rain.validTime == null ? '' : monthLabel(_rain.validTime!.year, _rain.validTime!.month);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      Panel(padding: const EdgeInsets.all(Space.l), divided: false, children: [
        if (snap.connectionState != ConnectionState.done)
          StateMessage(kind: StateKind.loading, compact: true, title: tr('Reading rainfall…'))
        else if (g == null)
          StateMessage(kind: StateKind.empty, compact: true, title: tr('No rainfall value here'), message: tr('The area lies outside the CHIRPS grid that was loaded.'))
        else ...[
          Row(children: [
            Expanded(child: StatValue(value: g.mean.round().toString(), unit: 'mm', caption: tr('Mean in the month'))),
            Expanded(
              child: g.cells > 1
                  ? StatValue(value: '${g.min.round()}–${g.max.round()}', unit: 'mm', caption: tr('Range'))
                  : const SizedBox.shrink(),
            ),
            Expanded(
              child: StatValue(
                value: g.percentOfNormal?.round().toString() ?? '',
                unit: '%',
                caption: tr('of the long-term mean'),
                missing: g.percentOfNormal == null ? tr('normal not loaded') : null,
              ),
            ),
          ]),
          const SizedBox(height: Space.s),
          _source(
              context,
              g.atCentreOnly
                  ? tr('The area is smaller than one CHIRPS cell (about 5.5 km): this is the value of the cell under its centre.')
                  : trf('Mean of {n} CHIRPS cells (about 5.5 km) whose centre lies inside the area.', {'n': g.cells})),
        ],
        const SizedBox(height: Space.s),
        _source(context, trf('CHIRPS v3 (UCSB) · {month} · satellite and station estimate, not a rain gauge on site', {'month': month})),
      ]),
    ]);
  }
}
