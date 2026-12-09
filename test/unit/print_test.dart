import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:test/test.dart';
import 'package:wanomaps_viewer/geo/utm.dart';
import 'package:wanomaps_viewer/intel/connectors/gov_maps.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';
import 'package:wanomaps_viewer/intel/intel_controller.dart';
import 'package:wanomaps_viewer/print/print_content.dart';
import 'package:wanomaps_viewer/print/print_geometry.dart';
import 'package:wanomaps_viewer/print/print_pdf.dart';
import 'package:wanomaps_viewer/print/print_style.dart';

void main() {
  group('print geometry', () {
    test('Mercator round trip', () {
      expect(lonOfX(mercX(117.15)), closeTo(117.15, 1e-9));
      expect(latOfY(mercY(-0.5)), closeTo(-0.5, 1e-9));
      expect(mercX(180), closeTo(20037508.34, 0.01));
    });

    test('MapLibre resolution: 512-pixel world', () {
      expect(metresPerPixel(0) * 512, closeTo(2 * 20037508.34, 0.1));
      expect(metresPerPixel(10), closeTo(metresPerPixel(9) / 2, 1e-9));
    });

    test('A4 is A3 scaled by 1/sqrt2 and every box stays on the page', () {
      for (final paper in Paper.values) {
        for (final landscape in [true, false]) {
          final l = printLayout(paper, landscape: landscape);
          for (final r in [l.map, l.panel, l.border]) {
            expect(r.x >= 0 && r.y >= 0 && r.right <= l.width + 1e-9 && r.bottom <= l.height + 1e-9, isTrue, reason: '$r on ${l.paperName}');
          }
        }
      }
      expect(printLayout(Paper.a4, landscape: true).width, closeTo(297, 0.1));
    });

    test('scale: 1 km across 100 mm at the equator is 1:10.000', () {
      final e = PrintExtent.around(lon: 117, lat: 0, widthM: 1000, heightM: 700);
      expect(scaleDenominator(e, 100), closeTo(10000, 1));
      expect(scaleText(10000), '1:10.000');
      expect(scaleText(123456), '1:123.000');
      expect(scaleText(987), '1:987');
    });

    test('scale bar picks a 1-2-5 length that fits', () {
      final b = scaleBarFor(10, 70); // 10 m per mm, 70 mm room → 500 m
      expect(b.metres, 500);
      expect(b.mm, 50);
      expect(b.km, isFalse);
      expect(distanceLabel(2000, km: true), '2 km');
      expect(distanceLabel(2500, km: true), '2.5 km');
    });

    test('grid values and labels', () {
      expect(gridInterval(1.2), 0.25);
      expect(gridValues(116.9, 117.6, 0.25), [117.0, 117.25, 117.5]);
      expect(degreeLabel(117.25, lat: false, step: 0.25), "117°15'00\"E");
      expect(degreeLabel(-0.5, lat: true, step: 0.5), "0°30'00\"S");
      expect(degreeLabel(110, lat: false, step: 5), "110°00'00\"E");
      expect(degreeLabel(117 + 5 / 60 + 30 / 3600, lat: false, step: 30 / 3600), "117°05'30\"E");
      expect(gridInterval(0.15), 2 / 60); // 9 arc-minutes across → every 2'
    });

    test('UTM grid lines sit on their UTM values, and northings run on across the equator', () {
      List<double> lonLat(PrintExtent e, (double, double) f) => [lonOfX(e.x0 + f.$1 * e.widthM), latOfY(e.y1 - f.$2 * e.heightM)];
      final e = PrintExtent.around(lon: 117.15, lat: -0.5, widthM: 20000, heightM: 14000);
      final g = utmGridLines(e);
      expect((g.zone, g.north, g.step), (50, false, 5000));
      for (final (v, path) in g.eastings) {
        final ll = lonLat(e, path[12]);
        expect(lonLatToUtm(ll[0], ll[1], zone: 50).easting, closeTo(v, 0.01));
      }
      for (final (v, path) in g.northings) {
        final ll = lonLat(e, path[12]);
        expect(lonLatToUtm(ll[0], ll[1], zone: 50).northing, closeTo(v, 0.01));
      }
      // a frame across the equator, centred north of it: one evenly spaced set of northings
      final eq = utmGridLines(PrintExtent.around(lon: 117.15, lat: 0.02, widthM: 20000, heightM: 14000));
      final ns = [for (final (v, _) in eq.northings) v];
      expect(eq.north, isTrue);
      expect(ns.first, lessThan(0), reason: 'south of the equator in a northern zone');
      for (var i = 1; i < ns.length; i++) {
        expect(ns[i] - ns[i - 1], eq.step);
      }
      expect(utmLabel(9944000), '9 944 000');
    });

    test('a grid line meets the frame edge where it crosses it', () {
      expect(edgeCrossing([(0.2, -0.1), (0.4, 1.1)], 0, atY: true), closeTo(0.2 + 0.2 / 12, 1e-12));
      expect(edgeCrossing([(-0.5, 0.3), (-0.1, 0.3)], 0, atY: false), isNull, reason: 'outside the frame');
    });

    test('snapshot plan keeps the on-screen width', () {
      final l = printLayout(Paper.a3, landscape: true);
      final p = snapshotPlan(frame: l.map, viewWidth: 411, zoom: 12, pixelRatio: 2.625);
      // same ground width: width * mpp(zoom') == 411 * mpp(12)
      expect(p.width * metresPerPixel(p.zoom), closeTo(411 * metresPerPixel(12), 1e-6 * 411 * metresPerPixel(12)));
      expect(p.width / p.height, closeTo(l.map.w / l.map.h, 0.01));
    });

    test('printing at a typed scale: the sheet frame shows exactly 1 : n of ground', () {
      final l = printLayout(Paper.a3, landscape: true);
      const lat = 0.13, w = 1200;
      final z = zoomForScale(scale: 50000, frameWmm: l.map.w, widthPx: w, lat: lat);
      final e = PrintExtent.around(lon: 117.47, lat: lat, widthM: w * metresPerPixel(z), heightM: 100);
      expect(scaleDenominator(e, l.map.w), closeTo(50000, 1));
      expect(screenScale(25.4 / 160), closeTo(1000, 1e-9), reason: 'one logical pixel of 1 m on the ground is 1:1000');
    });

    test('non-Latin-1 text is made safe for the PDF fonts', () {
      expect(pdfSafe('09:30–10:00 · 26 °C'), '09:30-10:00 · 26 °C');
      expect(pdfSafe('a\u4e2db'), 'a?b');
    });
  });

  test('builds a georeferenced PDF', () async {
    final pic = img.Image(width: 300, height: 216);
    img.fill(pic, color: img.ColorRgb8(200, 220, 200));
    final e = PrintExtent.around(lon: 117.15, lat: -0.5, widthM: 20000, heightM: 20000 * 243 / 335);
    for (final landscape in [true, false]) {
      final l = printLayout(Paper.a3, landscape: landscape);
      final bytes = await buildPrintPdf(PrintSheet(
        layout: l,
        utmGrid: !landscape, // the portrait sheet carries the UTM grid
        extent: e,
        mapImage: Uint8List.fromList(img.encodePng(pic)),
        title: 'Firespot Map',
        subtitle: 'Issued 4 December 2026, 14:05 WITA',
        legendTitle: 'LEGEND',
        legend: const [
          LegendEntry('Basemap: OpenStreetMap'),
          LegendEntry('Markers (3)', symbol: LegendSymbol.point, color: 0xFFE53935),
          LegendEntry('Tracks (1)', symbol: LegendSymbol.line, color: 0xFFD81B60),
          LegendEntry('Land cover 2025', symbol: LegendSymbol.classes, classes: [('Water', 0xFF1A5BAB), ('Trees', 0xFF358221)], note: 'Esri / Impact Observatory'),
          LegendEntry('Rainfall (mm)', symbol: LegendSymbol.classes, classes: [
            ('0–50 mm', 0xFF8C510A), ('50–100 mm', 0xFFD8B365), ('100–150 mm', 0xFFF6E8C3), ('150–200 mm', 0xFFC7EAE5),
            ('200–300 mm', 0xFF80CDC1), ('> 600 mm', 0xFF053061),
          ], note: 'October 2026 · CHIRPS v3 estimate'),
        ],
        infoTitle: 'MAP INFORMATION',
        info: const [
          ('Coordinate system', 'WGS 84 / Pseudo-Mercator (EPSG:3857)'),
          ('Map centre', '0.5000° S, 117.1500° E'),
          ('Extent', '117.0602° E – 117.2398° E\n0.5649° S – 0.4351° N'),
          ('Issued', '4 December 2026, 14:05 WITA'),
        ],
        disclaimer: 'For general information.',
        northLabel: 'NORTH',
        scaleLabel: 'Scale',
        note: 'Print at 100%',
        credits: '© OpenStreetMap contributors',
        logo: File('assets/brand/mark_gold.png').readAsBytesSync(),
      ));
      final text = String.fromCharCodes(bytes);
      expect(text, startsWith('%PDF'));
      expect(text, contains('/Viewport'));
      expect(text, contains('/GEO'));
      expect(text, contains('/EPSG 3857'));
      final out = Platform.environment['WANOMAPS_PRINT_OUT'];
      if (out != null) File('$out/print_${landscape ? 'landscape' : 'portrait'}.pdf').writeAsBytesSync(bytes);
    }
  });

  test('a government server that sent nothing is left out of the legend', () {
    final g = govLayers.first;
    PrintSheet sheet(FetchStatus status) => composeSheet(
          layout: printLayout(Paper.a4, landscape: true),
          extent: PrintExtent.around(lon: 117.15, lat: -0.5, widthM: 20000, heightM: 14000),
          mapImage: Uint8List(0),
          title: 'Map',
          basemapName: null,
          projectName: null,
          annotations: const [],
          tracks: 0,
          intel: IntelState(active: {g.def.id}, results: {g.def.id: LayerResult(status: status, tiles: 'https://x/{z}/{x}/{y}')}),
          attribution: 'WanoMaps',
          now: DateTime(2026, 12, 4),
        );
    expect(sheet(FetchStatus.ok).legend.map((e) => e.title), contains(g.def.name));
    expect(sheet(FetchStatus.error).legend, isEmpty, reason: 'the map shows "no data"; paper must agree');
  });

  test('the sheet names the UTM zone and spacing when the UTM grid is chosen', () {
    PrintSheet sheet(bool utm) => composeSheet(
          layout: printLayout(Paper.a4, landscape: true),
          extent: PrintExtent.around(lon: 117.15, lat: -0.5, widthM: 20000, heightM: 14000),
          mapImage: Uint8List(0),
          title: 'Map',
          basemapName: null,
          projectName: null,
          annotations: const [],
          tracks: 0,
          intel: const IntelState(),
          attribution: 'WanoMaps',
          now: DateTime(2026, 12, 4),
          utmGrid: utm,
        );
    String grid(PrintSheet s) => s.info.firstWhere((i) => i.$1 == 'Grid').$2;
    expect(grid(sheet(true)), 'UTM zone 50S (WGS 84), every 5 km');
    expect(sheet(true).utmGrid, isTrue);
    expect(grid(sheet(false)), 'geographic degrees (WGS 84)');
  });

  group('print style', () {
    final base = <String, Object?>{
      'version': 8,
      'sources': {
        'u-ann': {'type': 'geojson', 'data': {'type': 'FeatureCollection', 'features': []}},
        'u-fire': {'type': 'geojson', 'data': {'type': 'FeatureCollection', 'features': []}},
        'u-gps': {'type': 'geojson', 'data': {'type': 'FeatureCollection', 'features': []}},
      },
      'layers': [
        {'id': 'background', 'type': 'background'},
        {'id': 'u-fire-heat', 'type': 'heatmap', 'source': 'u-fire'},
        {'id': 'u-ann-line', 'type': 'line', 'source': 'u-ann'},
        {'id': 'u-ann-point', 'type': 'symbol', 'source': 'u-ann'},
        {'id': 'u-gps-dot', 'type': 'circle', 'source': 'u-gps'},
      ],
    };
    const fc = {'type': 'FeatureCollection', 'features': [{'type': 'Feature', 'properties': {}, 'geometry': {'type': 'Point', 'coordinates': [117, 0]}}]};

    test('data inline, icons become dots, GPS left out, rasters below the fires', () {
      final s = printStyle(base, data: {'u-ann': fc}, rasters: const [
        PrintRaster.tiles('landcover', 'https://x/{z}/{x}/{y}.png', opacity: 0.7),
        PrintRaster.image('chirps', 'file:///tmp/c.png', [[1, 2], [3, 2], [3, 0], [1, 0]]),
      ]);
      final ids = [for (final l in s['layers'] as List) (l as Map)['id']];
      expect(ids, ['background', 'print-landcover', 'print-chirps', 'u-fire-heat', 'u-ann-line', 'u-ann-dot']);
      expect(((s['sources'] as Map)['u-ann'] as Map)['data'], fc);
      expect(((s['sources'] as Map)['print-chirps'] as Map)['type'], 'image');
      // the original is untouched
      expect(((base['sources'] as Map)['u-ann'] as Map)['data'], isNot(fc));
    });

    test('layers set below the user\'s maps go above the PDF maps, below project layers; parts each get a source', () {
      final withMaps = <String, Object?>{
        ...base,
        'layers': [
          {'id': 'background', 'type': 'background'},
          {'id': 'ovl-1-image', 'type': 'raster'},
          {'id': 'anchor-below-maps', 'type': 'background'},
          {'id': 'wmp-a-0', 'type': 'fill'},
          {'id': 'u-fire-heat', 'type': 'heatmap', 'source': 'u-fire'},
        ],
      };
      final s = printStyle(withMaps, rasters: const [
        PrintRaster.tiles('landcover', 'https://x/{z}/{x}/{y}.png'),
        PrintRaster.tiles('pippib', 'https://a/{bbox-epsg-3857}\nhttps://b/{bbox-epsg-3857}', belowMaps: true),
        PrintRaster.tiles('rain', 'https://r/{z}/{x}/{y}.png', belowMaps: true),
      ]);
      expect([for (final l in s['layers'] as List) (l as Map)['id']], [
        'background', 'ovl-1-image', 'anchor-below-maps', 'print-pippib', 'print-pippib~1', 'print-rain', 'wmp-a-0',
        'print-landcover', 'u-fire-heat',
      ]);
      expect(((s['sources'] as Map)['print-pippib~1'] as Map)['tiles'], ['https://b/{bbox-epsg-3857}']);
    });

    test('hidden annotations stay hidden on paper', () {
      final s = printStyle(base, annotationsVisible: false);
      expect([for (final l in s['layers'] as List) (l as Map)['id']], ['background', 'u-fire-heat']);
    });
  });

  test('offline print keeps local sources and drops web tiles with their layers', () {
    final style = <String, Object?>{
      'sources': {
        'osm': {'type': 'raster', 'tiles': ['https://tile.openstreetmap.org/{z}/{x}/{y}.png']},
        'pdf': {'type': 'image', 'url': 'file:///maps/a.png'},
        'mine': {'type': 'geojson', 'data': {}},
      },
      'layers': [
        {'id': 'bg', 'type': 'background'},
        {'id': 'osm', 'source': 'osm'},
        {'id': 'pdf', 'source': 'pdf'},
        {'id': 'mine', 'source': 'mine'},
      ],
    };
    expect(onlineHosts(style), {'tile.openstreetmap.org'});
    final off = withoutOnlineSources(style);
    expect((off['sources'] as Map).keys, ['pdf', 'mine']);
    expect([for (final l in off['layers'] as List) (l as Map)['id']], ['bg', 'pdf', 'mine']);
  });
}
