import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/connectors/gov_maps.dart' show govProbeGet, resetGovProbes;
import 'package:wanomaps_viewer/intel/connectors/landcover.dart';
import 'package:wanomaps_viewer/intel/connectors/rain.dart';
import 'package:wanomaps_viewer/intel/connectors/weather.dart';
import 'package:wanomaps_viewer/intel/dataset.dart';

void main() {
  group('rain (IMERG via GIBS)', () {
    test('newest half-hour from a describe-domains answer', () {
      const xml = '<Domains><DimensionDomain><ows:Identifier>time</ows:Identifier>'
          '<Domain>2026-12-03/2026-12-03T09:30:00Z/PT30M</Domain><Size>1</Size></DimensionDomain></Domains>';
      expect(latestDomainTime(xml), DateTime.utc(2026, 12, 3, 9, 30));
    });

    test('several intervals: the latest end wins', () {
      const xml = '<Domain>2026-12-02T00:00:00Z/2026-12-02T23:30:00Z/PT30M,2026-12-03T00:00:00Z/2026-12-03T06:00:00Z/PT30M</Domain>';
      expect(latestDomainTime(xml), DateTime.utc(2026, 12, 3, 6));
    });

    test('no domain = no time (never a guessed time)', () {
      expect(latestDomainTime('<Domains></Domains>'), isNull);
      expect(latestDomainTime('<Domain></Domain>'), isNull);
    });

    test('tile URL carries the exact time', () {
      expect(imergTiles(DateTime.utc(2026, 12, 3, 9, 30)),
          'https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/IMERG_Precipitation_Rate_30min/default/2026-12-03T09:30:00Z/GoogleMapsCompatible_Level6/{z}/{y}/{x}.png');
      expect(imergDomainsUrl(DateTime.utc(2026, 12, 2, 23), DateTime.utc(2026, 12, 4, 1)), endsWith('/all/2026-12-02--2026-12-04.xml'));
    });

    test('rain is an observation (satellite estimate), not a forecast', () {
      expect(rainDataset.kind, DataKind.observation);
    });
  });

  group('land cover', () {
    test('an Esri outage reads "no data", never an empty map', () async {
      Future<LayerResult> fetch((int, String?) answer) {
        resetGovProbes();
        govProbeGet = (_) async => answer;
        return LandCoverConnector().fetch(area: AreaOfInterest.kalimantan, window: TimeWindow.h24, isCancelled: () => false);
      }

      final ok = await fetch((200, 'image/png'));
      expect(ok.status, FetchStatus.ok);
      expect(ok.drawn, isTrue);
      final down = await fetch((503, 'text/html'));
      expect(down.status, FetchStatus.error);
      expect(down.message, isNotEmpty);
      expect(down.tiles, isNotNull, reason: 'kept for the next try');
      expect(down.drawn, isFalse, reason: 'left out of the print legend and credits');
    });

    test('year from options, clamped to the published years', () {
      expect(landCoverYear(const {}), kLandCoverLastYear);
      expect(landCoverYear(const {'landcover.year': '2019'}), 2019);
      expect(landCoverYear(const {'landcover.year': '2010'}), kLandCoverFirstYear);
      expect(landCoverYear(const {'landcover.year': 'x'}), kLandCoverLastYear);
    });

    test('tile URL asks for the whole chosen year', () {
      final u = landCoverTiles(2025);
      expect(u, contains('time=${DateTime.utc(2025).millisecondsSinceEpoch},${DateTime.utc(2026).millisecondsSinceEpoch - 1}'));
      expect(u, contains('bbox={bbox-epsg-3857}'));
    });

    test('limitations say plantations are classed as trees', () {
      expect(landCoverDataset.limitations.join(' '), contains('plantation'));
    });
  });

  group('weather (Open-Meteo)', () {
    test('position is rounded to 0.01° before it is sent', () {
      final u = weatherUrl(117.153456, -0.502345);
      expect(u, contains('latitude=-0.50&longitude=117.15&'));
      expect(u, isNot(contains('117.1534')));
    });

    test('parses current, hourly and daily; missing values stay null', () {
      const body = '{"latitude":-0.52,"longitude":117.13,"utc_offset_seconds":28800,"timezone_abbreviation":"GMT+8",'
          '"elevation":4.0,"current":{"time":"2026-12-03T23:15","temperature_2m":26.4,"relative_humidity_2m":97,'
          '"precipitation":0.0,"weather_code":3,"cloud_cover":86,"wind_speed_10m":7.9,"wind_direction_10m":294},'
          '"hourly":{"time":["2026-12-03T23:00","2026-12-04T00:00"],"temperature_2m":[26.4,null],'
          '"precipitation_probability":[4,null],"precipitation":[0.0,null],"weather_code":[3,null]},'
          '"daily":{"time":["2026-12-03"],"weather_code":[81],"temperature_2m_max":[32.2],"temperature_2m_min":[24.8],'
          '"precipitation_sum":[6.6],"precipitation_probability_max":[95]}}';
      final w = parseWeather(body);
      expect(w.zone, 'WITA');
      expect(w.now!.temp, 26.4);
      expect(w.now!.precip, 0.0); // a real 0 from the provider stays 0
      expect(w.hours, hasLength(2));
      expect(w.hours[1].temp, isNull);
      expect(w.hours[1].prob, isNull);
      expect(w.hours[1].precip, isNull); // missing is not 0
      expect(w.days.single.prob, 95);
    });

    test('provider error and empty answers are errors, not an empty forecast', () {
      expect(() => parseWeather('{"error":true,"reason":"Latitude must be in range"}'), throwsA(isA<ConnectorException>()));
      expect(() => parseWeather('{"latitude":0}'), throwsA(isA<ConnectorException>()));
      expect(() => parseWeather('not json'), throwsA(isA<ConnectorException>()));
    });

    test('time zones and wind directions', () {
      expect(zoneName(const Duration(hours: 7), 'GMT+7'), 'WIB');
      expect(zoneName(const Duration(hours: 9), 'GMT+9'), 'WIT');
      expect(zoneName(const Duration(hours: 1), 'CET'), 'CET');
      expect(windFrom(294), 'NW');
      expect(windFrom(270), 'W');
      expect(windFrom(359), 'N');
      expect(windFrom(null), '');
    });

    test('weather is labelled as a forecast', () {
      expect(weatherDataset.kind, DataKind.forecast);
    });
  });
}
