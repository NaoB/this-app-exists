import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// The board, thread or file does not exist (any more).
class ChanNotFound implements Exception {
  const ChanNotFound();
}

/// Access to 4chan, behind an interface so tests can use fake data.
abstract class ChanApi {
  Future<List<ChanBoard>> boards();
  Future<List<ChanThread>> catalog(String board);
  Future<ThreadContent> thread(String board, int no);

  /// Downloads [media] (or its thumbnail) into [target]. [target] only exists
  /// once the download is complete.
  Future<void> download(ChanMedia media, File target, {bool thumb = false});
}

class HttpChanApi implements ChanApi {
  HttpChanApi({this.minInterval = const Duration(seconds: 1)});

  /// 4chan's API rules: at most one request per second.
  final Duration minInterval;

  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);

  /// Recent answers, reused when 4chan says nothing changed (another API rule).
  final _cache = <String, ({String modified, String body})>{};
  static const _cacheSize = 8;

  Future<void> _turn = Future.value();

  @override
  Future<List<ChanBoard>> boards() async =>
      compute(_boards, await _get('boards.json'));

  @override
  Future<List<ChanThread>> catalog(String board) async =>
      compute(_catalog, (board, await _get('$board/catalog.json')));

  @override
  Future<ThreadContent> thread(String board, int no) async =>
      compute(_thread, (board, await _get('$board/thread/$no.json')));

  Future<String> _get(String path) async {
    final turn = _turn;
    final done = Completer<void>();
    _turn = done.future;
    await turn;
    Timer(minInterval, done.complete);

    final cached = _cache[path];
    final request = await _client.getUrl(Uri.https('a.4cdn.org', path));
    if (cached != null) {
      request.headers.set(HttpHeaders.ifModifiedSinceHeader, cached.modified);
    }
    final response =
        await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode == HttpStatus.notModified && cached != null) {
      await response.drain<void>();
      return cached.body;
    }
    await _check(response);
    final body = await utf8.decoder
        .bind(response.timeout(const Duration(seconds: 30)))
        .join();
    final modified = response.headers.value(HttpHeaders.lastModifiedHeader);
    _cache.remove(path);
    if (modified != null) {
      _cache[path] = (modified: modified, body: body);
      if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    }
    return body;
  }

  @override
  Future<void> download(ChanMedia media, File target,
      {bool thumb = false}) async {
    final url = Uri.parse(thumb ? media.thumbUrl : media.url);
    final request = await _client.getUrl(url);
    final response =
        await request.close().timeout(const Duration(seconds: 30));
    await _check(response);
    final part = File('${target.path}.part');
    final sink = part.openWrite();
    try {
      await sink.addStream(response.timeout(const Duration(seconds: 30)));
    } finally {
      await sink.close();
    }
    await part.rename(target.path);
  }

  Future<void> _check(HttpClientResponse response) async {
    if (response.statusCode == HttpStatus.ok) return;
    await response.drain<void>();
    if (response.statusCode == HttpStatus.notFound) throw const ChanNotFound();
    throw HttpException('4chan answered ${response.statusCode}');
  }
}

// Parsed in a background isolate: a catalog can be over 1 MB of JSON.
List<ChanBoard> _boards(String body) =>
    parseBoards(jsonDecode(body) as Map<String, dynamic>);

List<ChanThread> _catalog((String, String) input) =>
    parseCatalog(input.$1, jsonDecode(input.$2) as List<dynamic>);

ThreadContent _thread((String, String) input) =>
    parseThread(input.$1, jsonDecode(input.$2) as Map<String, dynamic>);
