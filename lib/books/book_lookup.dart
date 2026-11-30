import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/parser.dart' as html;

enum BookSource {
  qidian('起点中文网'),
  weRead('微信读书'),
  douban('豆瓣读书'),
  openLibrary('Open Library');

  const BookSource(this.label);
  final String label;
}

String normalizeIsbn(String input) => input
    .trim()
    .replaceFirst(
      RegExp(r'^ISBN(?:-1[03])?\s*[:：]?\s*', caseSensitive: false),
      '',
    )
    .replaceAll(RegExp(r'[\s‐‑‒–—－-]'), '')
    .replaceAllMapped(
      RegExp(r'[０-９Ｘｘ]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
    )
    .toUpperCase();

bool isValidIsbn(String input) {
  final isbn = normalizeIsbn(input);
  if (RegExp(r'^97[89]\d{10}$').hasMatch(isbn)) {
    var sum = 0;
    for (var i = 0; i < isbn.length; i++) {
      sum += int.parse(isbn[i]) * (i.isEven ? 1 : 3);
    }
    return sum % 10 == 0;
  }
  if (RegExp(r'^\d{9}[\dX]$').hasMatch(isbn)) {
    var sum = 0;
    for (var i = 0; i < isbn.length; i++) {
      sum += (isbn[i] == 'X' ? 10 : int.parse(isbn[i])) * (10 - i);
    }
    return sum % 11 == 0;
  }
  return false;
}

class BookMatch {
  const BookMatch({
    required this.title,
    this.author = '',
    this.publisher = '',
    this.isbn = '',
    this.pages,
    this.cover,
    this.source = BookSource.openLibrary,
    this.category = '',
    this.description = '',
    this.qidianId,
  });
  final String title;
  final String author;
  final String publisher;
  final String isbn;
  final int? pages;
  final Uri? cover;
  final BookSource source;
  final String category, description;
  final int? qidianId;
}

Future<Uint8List> readLimitedBytes(Stream<List<int>> stream, int limit) async {
  final output = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    if (output.length + chunk.length > limit) {
      throw const FormatException('文件体积过大。');
    }
    output.add(chunk);
  }
  return output.takeBytes();
}

bool _isSafeRedirectTarget(Uri uri) {
  if (uri.scheme != 'https' || uri.userInfo.isNotEmpty) return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty ||
      host == 'localhost' ||
      host.endsWith('.local') ||
      host == '::1' ||
      host.startsWith('127.') ||
      host.startsWith('10.') ||
      host.startsWith('192.168.') ||
      host.startsWith('169.254.') ||
      RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.').hasMatch(host)) {
    return false;
  }
  return true;
}

Future<Uint8List> _request(Uri uri, int maxBytes) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..userAgent =
        'RecordEverything/0.4 (https://github.com/suyh1/record-everything)';
  Future<Uint8List> fetch() async {
    var current = uri;
    for (var hops = 0; hops < 4; hops++) {
      final request = await client.getUrl(current);
      request.followRedirects = false;
      bookCoverHeaders(current)?.forEach(request.headers.set);
      final response = await request.close();
      if (response.isRedirect) {
        await response.drain<void>();
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null || location.isEmpty) {
          throw HttpException('书目服务返回无效跳转', uri: current);
        }
        final next = current.resolve(location);
        if (!_isSafeRedirectTarget(next)) {
          throw HttpException('书目服务跳转到不安全地址', uri: next);
        }
        current = next;
        continue;
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('书目服务返回 ${response.statusCode}', uri: current);
      }
      return readLimitedBytes(response, maxBytes);
    }
    throw HttpException('书目服务跳转次数过多', uri: current);
  }

  try {
    return await fetch().timeout(const Duration(seconds: 9));
  } finally {
    client.close(force: true);
  }
}

final _doubanCoverHost = RegExp(r'^img\d*\.doubanio\.com$');
const _coverHosts = {
  'covers.openlibrary.org',
  'bookcover.yuewen.com',
  'cdn.weread.qq.com',
  'wfqqreader-1252317822.image.myqcloud.com',
};

Uri? _coverUri(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  final uri = Uri.tryParse(raw.startsWith('//') ? 'https:$raw' : raw);
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.userInfo.isEmpty &&
          !uri.hasPort &&
          (_coverHosts.contains(uri.host) ||
              _doubanCoverHost.hasMatch(uri.host))
      ? uri.replace(scheme: 'https')
      : null;
}

Map<String, String>? bookCoverHeaders(Uri uri) =>
    _doubanCoverHost.hasMatch(uri.host)
    ? const {'Referer': 'https://book.douban.com/'}
    : null;

Future<Uint8List> fetchBookCover(Uri uri, {BookRequest? request}) async {
  if (_coverUri(uri.toString()) == null) {
    throw const FormatException('封面链接无效。');
  }
  final path = switch (uri.host) {
    'bookcover.yuewen.com' => uri.path.replaceFirst(RegExp(r'/180$'), '/600'),
    'wfqqreader-1252317822.image.myqcloud.com' => uri.path.replaceFirst(
      '/s_',
      '/t6_',
    ),
    _ when _doubanCoverHost.hasMatch(uri.host) => uri.path.replaceFirst(
      '/subject/s/',
      '/subject/l/',
    ),
    _ => uri.path,
  };
  const limit = 12 * 1024 * 1024;
  final load = request ?? _request;
  if (path != uri.path) {
    try {
      return await load(uri.replace(path: path), limit);
    } on Exception {
      // The catalog thumbnail can still be used when a larger edition is unavailable.
    }
  }
  return load(uri, limit);
}

Uri bookLookupUri(String query) {
  final normalized = normalizeIsbn(query);
  if (isValidIsbn(normalized)) {
    return Uri.https('openlibrary.org', '/api/books', {
      'bibkeys': 'ISBN:$normalized',
      'format': 'json',
      'jscmd': 'data',
    });
  }
  final term = query.trim();
  if (term.isEmpty) throw const FormatException('请输入书名、作者或 ISBN。');
  // The service rejects free-text queries shorter than three characters.
  // A quoted phrase keeps short book titles and author names searchable.
  final keyword = term.runes.length < 3 ? jsonEncode(term) : term;
  return Uri.https('openlibrary.org', '/search.json', {
    'q': keyword,
    'lang': 'zh',
    'limit': '8',
    'fields':
        'key,title,author_name,cover_i,editions,editions.key,editions.title,'
        'editions.isbn,editions.publisher,editions.number_of_pages,editions.cover_i',
  });
}

typedef BookRequest = Future<Uint8List> Function(Uri uri, int limit);

Future<List<BookMatch>> lookupBooks(
  String input, {
  BookRequest? request,
  void Function(List<BookMatch>)? onResults,
}) async {
  final query = input
      .trim()
      .replaceFirstMapped(RegExp(r'^《(.+)》$'), (m) => m[1]!)
      .trim();
  if (query.isEmpty) throw const FormatException('请输入书名、作者或 ISBN。');
  final sources = isValidIsbn(query)
      ? [BookSource.openLibrary]
      : BookSource.values;
  final batches = <BookSource, List<BookMatch>>{};
  List<BookMatch> ordered() {
    final all = [for (final source in sources) ...?batches[source]];
    final term = query.toLowerCase();
    bool exact(BookMatch m) =>
        m.title.toLowerCase() == term || m.author.toLowerCase() == term;
    return [...all.where(exact), ...all.where((m) => !exact(m))];
  }

  await Future.wait(
    sources.map((source) async {
      try {
        batches[source] = await _searchCatalog(
          source,
          query,
          request ?? _request,
        );
      } on Exception {
        return;
      }
      if (batches[source]!.isNotEmpty) onResults?.call(ordered());
    }),
  );
  final results = ordered();
  if (results.isEmpty && batches.length != sources.length) {
    throw const FormatException('书目来源暂时无法完整查询。可重试，或返回手动填写。');
  }
  return results;
}

Object? _field(Object? row, String key) => row is Map ? row[key] : null;
String _text(Object? value) => value is String ? value.trim() : '';

Map _qidianInfo(String body) {
  final node = html
      .parse(body)
      .querySelector('script#vite-plugin-ssr_pageContext');
  if (node == null) throw const FormatException('无法识别起点书目');
  Object? data = jsonDecode(node.text);
  for (final key in ['pageContext', 'pageProps', 'pageData', 'bookInfo']) {
    data = _field(data, key);
  }
  if (data is! Map) throw const FormatException('无法识别起点书目');
  return data;
}

Future<int?> qidianWordCount(int id, {BookRequest? request}) async {
  final body = await (request ?? _request)(
    Uri.https('m.qidian.com', '/book/$id/'),
    2 * 1024 * 1024,
  );
  final info = _qidianInfo(utf8.decode(body, allowMalformed: true));
  return _positiveInt(info['bookId']) == id
      ? _positiveInt(info['wordsCnt'])
      : null;
}

Future<List<BookMatch>> _searchCatalog(
  BookSource source,
  String query,
  BookRequest request,
) async {
  Future<String> get(Uri uri) async =>
      utf8.decode(await request(uri, 2 * 1024 * 1024), allowMalformed: true);
  switch (source) {
    case BookSource.openLibrary:
      return parseBookLookup(
        query,
        jsonDecode(await get(bookLookupUri(query))),
      );
    case BookSource.qidian:
      final uri = Uri(
        scheme: 'https',
        host: 'm.qidian.com',
        pathSegments: ['so', '$query.html'],
      );
      final info = _qidianInfo(await get(uri));
      return _bookRows(
        info['records'],
        (row) => BookMatch(
          source: source,
          title: _text(row['bName']),
          author: _text(row['bAuth']),
          category: _text(row['cat']),
          description: _text(row['desc']),
          cover: _coverUri(row['imgUrl']),
          qidianId: _positiveInt(row['bid']),
        ),
      );
    case BookSource.weRead:
      final uri = Uri.https('weread.qq.com', '/web/search/global', {
        'keyword': query,
        'count': '8',
      });
      final rows = _field(jsonDecode(await get(uri)), 'books');
      return _bookRows(rows, (row) {
        final book = row['bookInfo'];
        if (book is! Map) return null;
        final isbn = normalizeIsbn(_text(book['isbn']));
        return BookMatch(
          source: source,
          title: _text(book['title']),
          author: _text(book['author']),
          publisher: _text(book['publisher']),
          isbn: isValidIsbn(isbn) ? isbn : '',
          description: _text(book['intro']),
          cover: _coverUri(book['cover']),
        );
      });
    case BookSource.douban:
      final uri = Uri.https('book.douban.com', '/j/subject_suggest', {
        'q': query,
      });
      return _bookRows(jsonDecode(await get(uri)), (row) {
        if (row['type'] != 'b') return null;
        return BookMatch(
          source: source,
          title: _text(row['title']),
          author: _text(row['author_name']),
          cover: _coverUri(row['pic']),
        );
      });
  }
}

List<BookMatch> _bookRows(Object? rows, BookMatch? Function(Map) parse) {
  if (rows is! List) throw const FormatException('书目格式无法识别。');
  final matches = <BookMatch>[];
  for (final row in rows.whereType<Map>()) {
    final match = parse(row);
    if (match != null && match.title.isNotEmpty) matches.add(match);
    if (matches.length == 8) break;
  }
  return matches;
}

List<BookMatch> parseBookLookup(String query, Object? response) {
  if (response is! Map) throw const FormatException('书目格式无法识别。');
  final isbn = normalizeIsbn(query);
  if (isValidIsbn(isbn)) {
    final edition = response['ISBN:$isbn'];
    if (edition is! Map || edition['title'] is! String) return [];
    final cover = edition['cover'];
    final url = cover is Map
        ? ['large', 'medium', 'small']
              .map((size) => _coverUri(cover[size]))
              .whereType<Uri>()
              .where((uri) => uri.host == 'covers.openlibrary.org')
              .firstOrNull
        : null;
    return [
      BookMatch(
        title: edition['title'] as String,
        author: _names(edition['authors']).join('、'),
        publisher: _names(edition['publishers']).join('、'),
        isbn: isbn,
        pages: _positiveInt(edition['number_of_pages']),
        cover: url ?? _isbnCover(isbn),
      ),
    ];
  }
  final docs = response['docs'];
  if (docs is! List) throw const FormatException('书目格式无法识别。');
  final matches = <BookMatch>[];
  for (final work in docs.whereType<Map>()) {
    final editions = work['editions'];
    final items = editions is Map ? editions['docs'] : null;
    final edition = items is List ? items.whereType<Map>().firstOrNull : null;
    final title = edition?['title'] ?? work['title'];
    if (title is! String || title.trim().isEmpty) continue;
    final editionCoverId = _positiveInt((edition ?? work)['cover_i']);
    final editionIsbn = _names(edition?['isbn']).where(isValidIsbn).firstOrNull;
    final coverId =
        editionCoverId ??
        (editionIsbn == null ? _positiveInt(work['cover_i']) : null);
    matches.add(
      BookMatch(
        title: title,
        author: _names(work['author_name']).join('、'),
        isbn: editionIsbn ?? '',
        publisher: _names(edition?['publisher']).join('、'),
        pages: _positiveInt(edition?['number_of_pages']),
        cover: coverId == null
            ? (editionIsbn == null ? null : _isbnCover(editionIsbn))
            : Uri.https('covers.openlibrary.org', '/b/id/$coverId-L.jpg', {
                'default': 'false',
              }),
      ),
    );
  }
  return matches;
}

Uri _isbnCover(String isbn) => Uri.https(
  'covers.openlibrary.org',
  '/b/isbn/${normalizeIsbn(isbn)}-L.jpg',
  {'default': 'false'},
);

Iterable<String> _names(Object? value) sync* {
  if (value is! List) return;
  for (final item in value) {
    final text = item is Map ? item['name'] : item;
    if (text is String && text.trim().isNotEmpty) yield text.trim();
  }
}

int? _positiveInt(Object? input) {
  final value = int.tryParse(input.toString());
  return value != null && value > 0 ? value : null;
}
