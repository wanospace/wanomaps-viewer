import 'dart:io';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/intel/http_cache.dart';

void main() {
  test('a maintenance page sent with HTTP 200 never replaces the cached data', () async {
    var body = 'latitude,longitude\n1,2\n';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => r.response
      ..write(body)
      ..close());
    final dir = Directory.systemTemp.createTempSync('cache');
    final cache = HttpCache(dir.path);
    final url = 'http://127.0.0.1:${server.port}/fires.csv';
    bool csv(String b) => b.startsWith('latitude,');

    final first = await cache.get(url, maxAge: const Duration(minutes: 20), accept: csv);
    expect(first.stale, isFalse);

    body = '<html>Down for maintenance</html>';
    final second = await cache.get(url, maxAge: const Duration(minutes: 20), force: true, accept: csv);
    expect(second.text, startsWith('latitude,'), reason: 'the last good copy is served');
    expect(second.stale, isTrue, reason: 'and marked as an old copy');

    final third = await cache.get(url, maxAge: const Duration(minutes: 20), accept: csv);
    expect(third.text, startsWith('latitude,'), reason: 'the cache file itself was not overwritten');

    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });
}
