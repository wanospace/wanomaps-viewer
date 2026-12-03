/// Small disk cache for provider downloads. Pure Dart (dart:io).
///
/// * One file per URL (name = SHA-1 of the URL) plus its download time in the file's mtime.
/// * A cached copy younger than `maxAge` is used without any request — no repeated downloads while
///   the user pans or re-opens the app.
/// * When the network fails, an older copy is returned and marked stale, so the user still sees the
///   last data **with its real age** (never silently as current).
/// * Total size is capped; the oldest files are removed first.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'dataset.dart';

const kIntelUserAgent = 'WanoMaps-Viewer/0.10 (mobile GIS viewer; Flutter)';

class CachedBody {
  const CachedBody(this.text, this.fetchedAt, {required this.fromCache, this.stale = false});
  final String text;
  final DateTime fetchedAt;
  final bool fromCache, stale;
  int get bytes => text.length;
}

class HttpCache {
  HttpCache(this.dir, {this.maxBytes = 40 * 1024 * 1024});
  final String dir;
  final int maxBytes;

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = kIntelUserAgent;

  File _file(String url) => File('$dir/${sha1.convert(utf8.encode(url))}.txt');

  /// Body of [url]; from cache when younger than [maxAge] (unless [force]).
  Future<CachedBody> get(String url, {required Duration maxAge, bool force = false}) async {
    final f = _file(url);
    final cached = f.existsSync() ? f : null;
    final age = cached == null ? null : DateTime.now().difference(cached.lastModifiedSync());
    if (!force && cached != null && age! < maxAge) {
      return CachedBody(cached.readAsStringSync(), cached.lastModifiedSync(), fromCache: true);
    }
    try {
      final text = await _download(url);
      Directory(dir).createSync(recursive: true);
      final tmp = File('${f.path}.part')..writeAsStringSync(text);
      tmp.renameSync(f.path);
      _trim();
      return CachedBody(text, DateTime.now(), fromCache: false);
    } on ConnectorException catch (e) {
      if (cached != null) {
        return CachedBody(cached.readAsStringSync(), cached.lastModifiedSync(), fromCache: true, stale: true);
      }
      rethrow;
    }
  }

  Future<String> _download(String url) async {
    try {
      final req = await _client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode == 404) {
        await res.drain<void>();
        throw ConnectorException('Not published by the provider (HTTP 404).');
      }
      if (res.statusCode >= 400) {
        await res.drain<void>();
        throw ConnectorException('Provider error (HTTP ${res.statusCode}).');
      }
      return await res.transform(utf8.decoder).join();
    } on SocketException {
      throw ConnectorException('No internet connection.', offline: true);
    } on HandshakeException {
      throw ConnectorException('Secure connection failed.', offline: true);
    } on TimeoutException {
      throw ConnectorException('The provider did not answer in time.', offline: true);
    } on HttpException catch (e) {
      throw ConnectorException('Download interrupted (${e.message}).', offline: true);
    }
  }

  int sizeBytes() {
    final d = Directory(dir);
    if (!d.existsSync()) return 0;
    return d.listSync().whereType<File>().fold(0, (s, f) => s + f.lengthSync());
  }

  void clear() {
    final d = Directory(dir);
    if (d.existsSync()) d.deleteSync(recursive: true);
  }

  void _trim() {
    final files = Directory(dir).listSync().whereType<File>().toList()
      ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    var total = files.fold<int>(0, (s, f) => s + f.lengthSync());
    for (final f in files) {
      if (total <= maxBytes) break;
      total -= f.lengthSync();
      f.deleteSync();
    }
  }
}
