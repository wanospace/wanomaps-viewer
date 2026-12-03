import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/app/settings.dart';

void main() {
  test('0.3 settings load: Esri basemap and key dropped, new options default on', () {
    final s = AppSettings.fromJson({'basemap': 'esri', 'esri_key': 'secret', 'coord_format': 'dms'});
    expect(s.basemap, 'osm');
    expect(s.coordFormat, 'dms');
    expect(s.tools, kAllTools);
    expect(s.onlineServices, isTrue);
    expect(s.toJson().containsKey('esri_key'), isFalse, reason: 'old key is not written back');
  });

  test('tool switches; Route hidden when online services are off', () {
    final s = const AppSettings().copyWith(tools: ['mark', 'route']);
    expect(s.tool('mark'), isTrue);
    expect(s.tool('draw'), isFalse);
    expect(s.tool('route'), isTrue);
    expect(s.copyWith(onlineServices: false).tool('route'), isFalse);
    final back = AppSettings.fromJson(s.copyWith(theme: 'dark', batterySaver: true).toJson());
    expect(back.tools, ['mark', 'route']);
    expect(back.theme, 'dark');
    expect(back.batterySaver, isTrue);
  });
}
