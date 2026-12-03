import 'package:test/test.dart';
import 'package:wanomaps_viewer/online/online.dart';

void main() {
  test('village, district, city, province from a Nominatim address (real answers)', () {
    // nominatim reverse, Samarinda (-0.5022, 117.1536)
    expect(
      formatPlace({'village': 'Pelabuhan', 'city_district': 'Samarinda Kota', 'city': 'Samarinda', 'state': 'Kalimantan Timur', 'country': 'Indonesia'}),
      'Pelabuhan, Samarinda Kota, Samarinda, Kalimantan Timur',
    );
    // hamlet and village with the same name are written once
    expect(
      formatPlace({'hamlet': 'Kenyamukan', 'village': 'Kenyamukan', 'county': 'Kutai Timur', 'state': 'Kalimantan Timur'}),
      'Kenyamukan, Kutai Timur, Kalimantan Timur',
    );
  });

  test('nothing known stays unknown', () {
    expect(formatPlace({}), isNull);
    expect(formatPlace({'country': 'Indonesia'}), 'Indonesia');
  });
}
