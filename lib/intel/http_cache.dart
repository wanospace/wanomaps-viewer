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
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../app/app_info.dart';

import 'dataset.dart';

const kIntelUserAgent = kUserAgent;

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

  /// Body of [url]; from cache when younger than [maxAge] (unless [force]). A download that [accept]
  /// rejects (e.g. a maintenance page sent with HTTP 200) is treated like a failed download: it never
  /// replaces the cached copy.
  Future<CachedBody> get(String url, {required Duration maxAge, bool force = false, bool Function(String body)? accept}) async {
    final f = _file(url);
    final cached = f.existsSync() ? f : null;
    final age = cached == null ? null : DateTime.now().difference(cached.lastModifiedSync());
    if (!force && cached != null && age! < maxAge) {
      return CachedBody(cached.readAsStringSync(), cached.lastModifiedSync(), fromCache: true);
    }
    try {
      final text = await _download(url);
      if (accept != null && !accept(text)) throw ConnectorException('Unexpected answer from the provider.', offline: true);
      Directory(dir).createSync(recursive: true);
      final tmp = File('${f.path}.part')..writeAsStringSync(text);
      tmp.renameSync(f.path);
      _trim();
      return CachedBody(text, DateTime.now(), fromCache: false);
    } on ConnectorException {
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
      if (res.statusCode == 429 || res.statusCode >= 500) {
        await res.drain<void>();
        throw ConnectorException(_busy(res.statusCode), offline: true);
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

  /// Bytes [start]..[end] (inclusive) of [url] by an HTTP range request; cached like [get].
  /// Use a long [maxAge] for files that never change once published.
  Future<Uint8List> getRange(String url, int start, int end, {required Duration maxAge, bool force = false}) async {
    final f = File('$dir/${sha1.convert(utf8.encode('$url#$start-$end'))}.bin');
    final cached = f.existsSync() ? f : null;
    if (!force && cached != null && DateTime.now().difference(cached.lastModifiedSync()) < maxAge) {
      return cached.readAsBytesSync();
    }
    try {
      final bytes = await _downloadRange(url, start, end);
      Directory(dir).createSync(recursive: true);
      final tmp = File('${f.path}.part')..writeAsBytesSync(bytes);
      tmp.renameSync(f.path);
      _trim();
      return bytes;
    } on ConnectorException {
      if (cached != null) return cached.readAsBytesSync();
      rethrow;
    }
  }

  Future<Uint8List> _downloadRange(String url, int start, int end) async {
    try {
      final req = await _client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode == 404) {
        await res.drain<void>();
        throw ConnectorException('Not published by the provider (HTTP 404).');
      }
      if (res.statusCode == 429 || res.statusCode >= 500) {
        await res.drain<void>();
        throw ConnectorException(_busy(res.statusCode), offline: true);
      }
      if (res.statusCode != 206 && res.statusCode != 200) {
        await res.drain<void>();
        throw ConnectorException('Provider error (HTTP ${res.statusCode}).');
      }
      final b = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        b.add(chunk);
      }
      final all = b.takeBytes();
      // a server that ignores Range sends the whole file: cut out the part asked for
      if (res.statusCode == 200) {
        if (all.length <= end) throw ConnectorException('Provider sent a shorter file than expected.');
        return Uint8List.sublistView(all, start, end + 1);
      }
      return all;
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

  /// Too many requests or a server fault: temporary, so callers treat it like being offline (keep the
  /// cached copy, do not conclude that the data does not exist).
  static String _busy(int code) => code == 429
      ? 'The provider is busy (too many requests). Try again in a few minutes.'
      : 'The provider has a temporary problem. Try again later.';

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
