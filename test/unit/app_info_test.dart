import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/app/app_info.dart';

void main() {
  test('app version equals the pubspec version, and the User-Agent carries it', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final v = RegExp(r'^version:\s*([0-9.]+)\+', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(kAppVersion, v);
    expect(kUserAgent, startsWith('WanoMaps/$v '));
  });
}
