import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;

import '../books/book_lookup.dart' show readLimitedBytes;
import 'screen_store.dart';

enum PosterSource {
  douban('豆瓣'),
  tmdb('TMDB');

  const PosterSource(this.label);
  final String label;
}

class PosterMatch {
  const PosterMatch(
    this.title,
    this.year,
    this.kind,
    this.source,
    this.thumb,
    this.poster, {
    this.tmdbId,
  });
  final String title;
  final String year;
  final ScreenKind kind;
  final PosterSource source;
  final Uri thumb;
  final Uri poster;
  final int? tmdbId;
}

String _year(Object? value) =>
    RegExp(r'\b(?:18|19|20)\d{2}\b').firstMatch('$value')?.group(0) ?? '';

List<PosterMatch> parseDouban(String body) {
  final rows = jsonDecode(body);
  if (rows is! List) throw const FormatException('豆瓣搜索格式已变更');
  final matches = <PosterMatch>[];
  for (final row in rows.whereType<Map>()) {
    final title = row['title'];
    final uri = Uri.tryParse(row['img']?.toString() ?? '');
    if (row['type'] != 'movie' ||
        title is! String ||
        title.trim().isEmpty ||
        uri == null ||
        uri.scheme != 'https' ||
        !RegExp(r'^img\d*\.doubanio\.com$').hasMatch(uri.host)) {
      continue;
    }
    matches.add(
      PosterMatch(
        title.trim(),
        _year(row['year']),
        (int.tryParse('${row['episode']}') ?? 0) > 0
            ? ScreenKind.tv
            : ScreenKind.movie,
        PosterSource.douban,
        uri,
        uri.replace(
          path: uri.path.replaceFirst('/s_ratio_poster/', '/m_ratio_poster/'),
        ),
      ),
    );
  }
  return matches;
}

List<PosterMatch> parseTmdb(String body) {
  final page = html.parse(body);
  final results = page.querySelector('.search_results');
  if (results == null) throw const FormatException('TMDB 搜索格式已变更');
  final matches = <PosterMatch>[];
  final seen = <String>{};
  for (final card in results.querySelectorAll('[data-object-id], .card.v4')) {
    final anchor = card.querySelector('a[href^="/movie/"], a[href^="/tv/"]');
    final image = anchor?.querySelector('img');
    final link = anchor?.attributes['href'];
    final title = image?.attributes['alt']?.trim();
    final uri = Uri.tryParse(image?.attributes['src'] ?? '');
    if (link == null ||
        title == null ||
        title.isEmpty ||
        uri == null ||
        !{'media.themoviedb.org', 'image.tmdb.org'}.contains(uri.host) ||
        uri.pathSegments.isEmpty ||
        !seen.add(link)) {
      continue;
    }
    final file = uri.pathSegments.last;
    if (!RegExp(r'^[\w-]+\.(jpg|png|webp)$').hasMatch(file)) continue;
    final kind = link.startsWith('/tv/') ? ScreenKind.tv : ScreenKind.movie;
    matches.add(
      PosterMatch(
        title,
        _year(card.querySelector('.release_date')?.text),
        kind,
        PosterSource.tmdb,
        Uri.https('image.tmdb.org', '/t/p/w154/$file'),
        Uri.https('image.tmdb.org', '/t/p/w500/$file'),
        tmdbId: int.tryParse(
          RegExp(r'^/(?:movie|tv)/(\d+)').firstMatch(link)?.group(1) ?? '',
        ),
      ),
    );
    if (matches.length == 12) break;
  }
  return matches;
}

List<PosterMatch> parseTmdbApi(String body) {
  final data = jsonDecode(body);
  if (data is! Map || data['results'] is! List) {
    throw const FormatException('TMDB 搜索结果无法识别');
  }
  final matches = <PosterMatch>[];
  for (final row in (data['results'] as List).whereType<Map>()) {
    final type = row['media_type'];
    if (type != 'movie' && type != 'tv') continue;
    final movie = type == 'movie';
    final title = row[movie ? 'title' : 'name'];
    final path = row['poster_path'];
    if (title is! String ||
        title.trim().isEmpty ||
        path is! String ||
        !RegExp(r'^/[\w-]+\.(jpg|png|webp)$').hasMatch(path)) {
      continue;
    }
    matches.add(
      PosterMatch(
        title.trim(),
        _year(row[movie ? 'release_date' : 'first_air_date']),
        movie ? ScreenKind.movie : ScreenKind.tv,
        PosterSource.tmdb,
        Uri.https('image.tmdb.org', '/t/p/w154$path'),
        Uri.https('image.tmdb.org', '/t/p/w500$path'),
        tmdbId: row['id'] as int?,
      ),
    );
    if (matches.length == 12) break;
  }
  return matches;
}

class TmdbAccessDenied implements Exception {
  const TmdbAccessDenied();
}

typedef PosterRequest = Future<Uint8List> Function(
  Uri uri,
  int limit, {
  String? bearer,
});

class PosterLookup {
  PosterLookup({
    PosterRequest? request,
    String savedToken = '',
    this.persistToken,
  }) : _request = request ?? _fetch,
       _token = savedToken,
       _remembered = savedToken.isNotEmpty;
  final PosterRequest _request;
  final void Function(String)? persistToken;
  String _token;
  bool _remembered;
  String get token => _token;
  bool get remembered => _remembered;

  Future<String> tmdbPage(String path) async => utf8.decode(
    await _request(
      Uri.https('www.themoviedb.org', path, {'language': 'zh-CN'}),
      4 * 1024 * 1024,
    ),
  );

  Future<Map<String, dynamic>> tmdbDetails(
    String path, {
    String? append,
  }) async {
    final uri = Uri.https('api.themoviedb.org', '/3$path', {
      'language': 'zh-CN',
      'append_to_response': ?append,
    });
    return jsonDecode(
      utf8.decode(await _request(uri, 4 * 1024 * 1024, bearer: _token)),
    ) as Map<String, dynamic>;
  }

  void configure(String value, {required bool remember}) {
    final token = value.trim();
    persistToken?.call(remember ? token : '');
    if (_token != token) {
      _results.removeWhere((key, _) => key.$1 == PosterSource.tmdb);
    }
    _token = token;
    _remembered = remember && token.isNotEmpty;
  }

  final _results = <(PosterSource, String), Future<List<PosterMatch>>>{};
  final _thumbs = <Uri, Future<Uint8List>>{};

  Future<List<PosterMatch>> search(PosterSource source, String input) {
    final query = input.trim();
    if (query.isEmpty) return Future.value([]);
    return _cached(_results, (
      source,
      query.toLowerCase(),
    ), () => _search(source, query));
  }

  Future<Uint8List> thumbnail(PosterMatch match) =>
      _cached(_thumbs, match.thumb, () => _request(match.thumb, 512 * 1024));

  Future<V> _cached<K, V>(
    Map<K, Future<V>> cache,
    K key,
    Future<V> Function() load,
  ) {
    final cached = cache.remove(key);
    if (cached != null) return cache[key] = cached;
    if (cache.length >= 48) cache.remove(cache.keys.first);
    late final Future<V> future;
    future = load().onError((Object e, StackTrace s) {
      if (identical(cache[key], future)) cache.remove(key);
      Error.throwWithStackTrace(e, s);
    });
    return cache[key] = future;
  }

  Future<List<PosterMatch>> _search(PosterSource source, String query) async {
    final douban = source == PosterSource.douban;
    if (!douban && _token.isNotEmpty) {
      final uri = Uri.https('api.themoviedb.org', '/3/search/multi', {
        'query': query,
        'language': 'zh-CN',
        'include_adult': 'false',
      });
      return parseTmdbApi(
        utf8.decode(await _request(uri, 512 * 1024, bearer: _token)),
      );
    }
    final uri = douban
        ? Uri.https('movie.douban.com', '/j/subject_suggest', {'q': query})
        : Uri.https('www.themoviedb.org', '/search', {
            'query': query,
            'language': 'zh-CN',
          });
    final bytes = await _request(uri, 2 * 1024 * 1024);
    final body = utf8.decode(bytes);
    return douban ? parseDouban(body) : await compute(parseTmdb, body);
  }

  Future<Uint8List> download(PosterMatch match) async {
    Future<Uint8List> load(Uri uri) async {
      final bytes = uri == match.thumb
          ? await thumbnail(match)
          : await _request(uri, 5 * 1024 * 1024);
      // Some image servers send an HTML error page with status 200.
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
      try {
        (await codec.getNextFrame()).image.dispose();
      } finally {
        codec.dispose();
      }
      return bytes;
    }

    try {
      return await load(match.poster);
    } catch (_) {
      if (match.poster == match.thumb) rethrow;
      return load(match.thumb);
    }
  }
}

const _userAgent =
    'RecordEverything/0.2 (https://github.com/suyh1/record-everything)';

Future<Uint8List> _fetch(Uri uri, int limit, {String? bearer}) async {
  final client = HttpClient()
    ..userAgent = _userAgent
    ..connectionTimeout = const Duration(seconds: 4);
  Future<Uint8List> fetch() async {
    final request = await client.getUrl(uri);
    request.followRedirects =
        bearer == null && uri.host == 'www.themoviedb.org';
    if (bearer != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
    }
    if (uri.host.endsWith('.doubanio.com')) {
      request.headers.set('Referer', 'https://movie.douban.com/');
    }
    final response = await request.close();
    if (bearer != null &&
        (response.statusCode == 401 || response.statusCode == 403)) {
      throw const TmdbAccessDenied();
    }
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    return readLimitedBytes(response, limit);
  }

  try {
    return await fetch().timeout(const Duration(seconds: 8));
  } finally {
    client.close(force: true);
  }
}
