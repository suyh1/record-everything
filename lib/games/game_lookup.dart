import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../books/book_cover.dart' show resizeBookCover;
import '../books/book_lookup.dart' show readLimitedBytes;

String _text(Object? value) => value is String ? value.trim() : '';

Uri? _image(Object? value) {
  final uri = Uri.tryParse(_text(value));
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host != 'lain.bgm.tv' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  return uri.replace(scheme: 'https');
}

class GameSubject {
  GameSubject._(this.data);
  final Map<String, dynamic> data;

  static GameSubject? parse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['type'] != 4 ||
        value['id'] is! int ||
        (value['id'] as int) <= 0 ||
        (_text(value['name']).isEmpty && _text(value['name_cn']).isEmpty)) {
      return null;
    }
    return GameSubject._(value);
  }

  int get id => data['id'] as int;
  String get original => _text(data['name']);
  String get title =>
      _text(data['name_cn']).isEmpty ? original : _text(data['name_cn']);
  String get summary => _text(data['summary']);
  String get date => _text(data['date'] ?? data['air_date']);
  String get kind => _text(data['platform']);
  Uri? _art(String size) {
    final images = data['images'];
    return images is Map ? _image(images[size]) : null;
  }

  Uri? get thumb => _art('small') ?? _art('grid') ?? _art('common');
  Uri? get cover => _art('large') ?? _art('medium') ?? _art('common') ?? thumb;

  List<String> field(String key) {
    final box = data['infobox'];
    if (box is! List) return [];
    final values = <String>{};
    for (final row in box.whereType<Map>()) {
      if (row['key'] != key) continue;
      final value = row['value'];
      if (value is List) {
        for (final item in value) {
          values.add(_text(item is Map ? item['v'] : item));
        }
      } else {
        values.add(_text(value));
      }
    }
    return values.where((v) => v.isNotEmpty).toList();
  }

  String get caption => [
    if (original.isNotEmpty && original != title) original,
    if (date.isNotEmpty) date,
    if (kind.isNotEmpty) kind,
    ...field('平台'),
  ].join(' · ');
}

int? bangumiLinkId(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null ||
      !{'https', 'http'}.contains(uri.scheme) ||
      !{'bgm.tv', 'bangumi.tv', 'chii.in'}.contains(uri.host) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  final match = RegExp(r'^/subject/([1-9][0-9]*)/?$').firstMatch(uri.path);
  return match == null ? null : int.tryParse(match.group(1)!);
}

typedef GameRequest = Future<Uint8List> Function(
  Uri url,
  int limit, {
  Map<String, dynamic>? body,
});

class GameLookup {
  const GameLookup({GameRequest request = _request}) : _load = request;
  final GameRequest _load;
  static const _api = 'api.bgm.tv';
  static const _jsonLimit = 2 * 1024 * 1024;

  Future<GameSubject> detail(int id) async {
    final raw = await _load(Uri.https(_api, '/v0/subjects/$id'), _jsonLimit);
    final subject = GameSubject.parse(jsonDecode(utf8.decode(raw)));
    if (subject == null || subject.id != id) {
      throw const FormatException('这个条目不是可导入的游戏。');
    }
    return subject;
  }

  Future<List<GameSubject>> search(String term) async {
    final query = term.trim();
    if (query.isEmpty) return [];
    Object? rows;
    try {
      final bytes = await _load(
        Uri.https(_api, '/v0/search/subjects', {'limit': '12'}),
        _jsonLimit,
        body: {
          'keyword': query,
          'filter': {
            'type': [4],
          },
        },
      );
      rows = jsonDecode(utf8.decode(bytes, allowMalformed: true))['data'];
      if (rows is! List) throw const FormatException('缺少搜索结果。');
    } on TimeoutException {
      rethrow;
    } catch (_) {
      final uri = Uri(
        scheme: 'https',
        host: _api,
        pathSegments: ['search', 'subject', query],
        queryParameters: {
          'type': '4',
          'responseGroup': 'medium',
          'max_results': '12',
        },
      );
      final legacy = jsonDecode(
        utf8.decode(await _load(uri, _jsonLimit), allowMalformed: true),
      );
      if (legacy is Map && legacy['results'] == 0) return [];
      rows = legacy is Map ? legacy['list'] : null;
      if (rows is! List) throw const FormatException('无法读取搜索结果。');
    }
    return rows.map(GameSubject.parse).whereType<GameSubject>().toList();
  }

  Future<Uint8List> thumbnail(Uri uri) => _load(uri, 800 * 1024);
  Future<Uint8List> cover(GameSubject subject) async {
    final uri = subject.cover;
    if (uri == null) throw const FormatException('此条目暂无封面。');
    return resizeBookCover(await _load(uri, 8 * 1024 * 1024));
  }
}

final HttpClient _sharedGameClient = HttpClient()
  ..connectionTimeout = const Duration(seconds: 4)
  ..idleTimeout = const Duration(seconds: 15)
  ..userAgent =
      'suyh1/record-everything/0.4 (https://github.com/suyh1/record-everything)';

Future<Uint8List> _request(
  Uri uri,
  int limit, {
  Map<String, dynamic>? body,
}) async {
  Future<Uint8List> read() async {
    final req = body == null
        ? await _sharedGameClient.getUrl(uri)
        : await _sharedGameClient.postUrl(uri);
    req.followRedirects = false;
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close();
    if (res.statusCode != HttpStatus.ok) {
      await res.drain<void>();
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
    }
    return readLimitedBytes(res, limit);
  }

  return read().timeout(const Duration(seconds: 9));
}
