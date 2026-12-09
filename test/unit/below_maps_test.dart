import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/intel/catalog.dart';

void main() {
  test('data layers are drawn below the user maps unless moved on top', () {
    expect(rasterBelowMaps(const {}, 'chirps'), isTrue);
    expect(rasterBelowMaps({belowMapsKey('chirps'): 'off'}, 'chirps'), isFalse);
    expect(rasterBelowMaps({belowMapsKey('chirps'): 'on'}, 'chirps'), isTrue);
  });
}
