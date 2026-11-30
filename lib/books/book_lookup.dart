import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  });
  final String title;
  final String author;
  final String publisher;
  final String isbn;
  final int? pages;
  final Uri? cover;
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

Future<Uint8List> _request(Uri uri, int maxBytes) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..userAgent =
        'RecordEverything/0.1 (https://github.com/suyh1/record-everything)';
  Future<Uint8List> fetch() async {
    final request = await client.getUrl(uri);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('书目服务返回 ${response.statusCode}', uri: uri);
    }
    return readLimitedBytes(response, maxBytes);
  }

  try {
    return await fetch().timeout(const Duration(seconds: 9));
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List> fetchBookCover(Uri uri) async {
  if (uri.scheme != 'https' || uri.host != 'covers.openlibrary.org') {
    throw const FormatException('封面链接无效。');
  }
  return _request(uri, 12 * 1024 * 1024);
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

Future<List<BookMatch>> lookupBooks(String query) async {
  final bytes = await _request(bookLookupUri(query), 2 * 1024 * 1024);
  return parseBookLookup(query, jsonDecode(utf8.decode(bytes)));
}

List<BookMatch> parseBookLookup(String query, Object? response) {
  if (response is! Map) throw const FormatException('书目格式无法识别。');
  final isbn = normalizeIsbn(query);
  if (isValidIsbn(isbn)) {
    final edition = response['ISBN:$isbn'];
    if (edition is! Map || edition['title'] is! String) return [];
    final cover = edition['cover'];
    final url = cover is Map && cover['large'] is String
        ? Uri.tryParse(cover['large'] as String)
        : null;
    return [
      BookMatch(
        title: edition['title'] as String,
        author: _names(edition['authors']).join('、'),
        publisher: _names(edition['publishers']).join('、'),
        isbn: isbn,
        pages: _positiveInt(edition['number_of_pages']),
        cover: url?.host == 'covers.openlibrary.org'
            ? url!.replace(scheme: 'https')
            : null,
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
    final coverId = _positiveInt((edition ?? work)['cover_i']);
    matches.add(
      BookMatch(
        title: title,
        author: _names(work['author_name']).join('、'),
        isbn: _names(edition?['isbn']).where(isValidIsbn).firstOrNull ?? '',
        publisher: _names(edition?['publisher']).join('、'),
        pages: _positiveInt(edition?['number_of_pages']),
        cover: coverId == null
            ? null
            : Uri.https('covers.openlibrary.org', '/b/id/$coverId-L.jpg', {
                'default': 'false',
              }),
      ),
    );
  }
  return matches;
}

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
