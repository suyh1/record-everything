import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_everything/books/book_lookup.dart';

void main() {
  test('Chinese catalogs return selectable results while a slower source is pending', () async {
    final pending = Completer<Uint8List>();
    final early = Completer<List<BookMatch>>();
    final search = lookupBooks(
      ' 《一世之尊》 ',
      request: (uri, _) async {
        switch (uri.host) {
          case 'weread.qq.com':
            expect(uri.queryParameters['keyword'], '一世之尊');
            return utf8.encode(
              jsonEncode({
                'books': [
                  {
                    'bookInfo': {'title': '一世之尊外传', 'author': '另一位'},
                  },
                  {
                    'bookInfo': {
                      'title': '一世之尊',
                      'author': '爱潜水的乌贼',
                      'intro': '作品简介',
                      'cover': 'https://wfqqreader-1252317822.image.myqcloud.com/cover/590/462590/s_462590.jpg',
                    },
                  },
                ],
              }),
            );
          case 'book.douban.com':
            return utf8.encode(
              '[{"type":"a","title":"作者条目"},{"type":"b","title":"一世之尊","pic":"https://example.com/a.jpg"}]',
            );
          case 'm.qidian.com':
            return utf8.encode('<html>无结果数据</html>');
          case 'openlibrary.org':
            return pending.future;
          default:
            throw StateError('Unexpected host');
        }
      },
      onResults: (rows) {
        if (!early.isCompleted &&
            rows.any((m) => m.source == BookSource.weRead)) {
          early.complete(rows);
        }
      },
    );
    final interim = await early.future;
    expect(interim.first.title, '一世之尊');
    pending.completeError(const SocketException('offline'));
    final hits = await search;
    expect(hits.map((m) => m.title), ['一世之尊', '一世之尊', '一世之尊外传']);
    expect(hits.first.description, '作品简介');
    expect(hits[1].source, BookSource.douban);
    expect(hits[1].cover, isNull);
  });

  test('ISBN searches stay edition-specific and distinguish an empty result from a failed query', () async {
    final empty = await lookupBooks(
      'ISBN 978-0-441-17271-9',
      request: (uri, _) async {
        expect(uri.host, 'openlibrary.org');
        expect(uri.queryParameters['bibkeys'], 'ISBN:9780441172719');
        return utf8.encode('{}');
      },
    );
    expect(empty, isEmpty);
    await expectLater(
      lookupBooks(
        '一世之尊',
        request: (_, _) async => throw const SocketException('offline'),
      ),
      throwsFormatException,
    );
    final urls = <String>[];
    await fetchBookCover(
      Uri.parse('https://img3.doubanio.com/view/subject/s/public/cover.jpg'),
      request: (uri, _) async {
        urls.add(uri.path);
        if (urls.length == 1) throw const SocketException('no large cover');
        return Uint8List(10);
      },
    );
    expect(urls, [
      '/view/subject/l/public/cover.jpg',
      '/view/subject/s/public/cover.jpg',
    ]);
  });
  test('quotes short title searches by Unicode code point and leaves longer authors unchanged', () {
    for (final (typed, expected) in [
      ('  三体  ', '"三体"'),
      ('𠀀文', '"𠀀文"'),
      ('  刘慈欣  ', '刘慈欣'),
    ]) {
      final uri = bookLookupUri(typed);
      expect(uri.scheme, 'https');
      expect(uri.host, 'openlibrary.org');
      expect(uri.path, '/search.json');
      final params = uri.queryParameters;
      expect(params['q'], expected);
      expect(params['lang'], 'zh');
      expect(params['limit'], '8');
      expect(
        params['fields']!.split(','),
        containsAll([
          'title',
          'author_name',
          'cover_i',
          'editions',
          'editions.key',
          'editions.cover_i',
        ]),
      );
    }
  });

  test(
    'cover and publication data follow the selected edition when one exists',
    () {
      final matches = parseBookLookup('三体', {
        'docs': [
          {'title': '三体', 'cover_i': 101},
          {
            'title': '英文作品题名',
            'author_name': ['刘慈欣'],
            'cover_i': 102,
            'editions': {
              'docs': [
                {
                  'key': '/books/OL1M',
                  'title': '中文版本',
                  'publisher': ['科幻世界'],
                  'isbn': ['9787536692930'],
                },
              ],
            },
          },
          {
            'title': '其他作品',
            'cover_i': 103,
            'editions': {
              'docs': [
                {'key': '/books/OL2M', 'title': '配图版本', 'cover_i': 200},
              ],
            },
          },
        ],
      });
      expect(matches.first.cover?.path, '/b/id/101-L.jpg');
      final edition = matches[1];
      expect(
        (edition.title, edition.author, edition.publisher, edition.isbn),
        ('中文版本', '刘慈欣', '科幻世界', '9787536692930'),
      );
      expect(edition.cover?.path, '/b/isbn/9787536692930-L.jpg');
      expect(edition.cover?.queryParameters['default'], 'false');
      expect(edition.pages, isNull);
      expect(matches.last.cover?.path, '/b/id/200-L.jpg');
    },
  );

  test('unlisted edition fields leave usable title and author results', () {
    final matches = parseBookLookup('三体', {
      'docs': [
        {
          'title': '三体',
          'author_name': ['刘慈欣'],
          'editions': {'docs': <Object>[]},
        },
        {
          'title': '三体Ⅱ',
          'author_name': ['刘慈欣'],
        },
      ],
    });
    expect(matches.map((match) => match.title), ['三体', '三体Ⅱ']);
    for (final match in matches) {
      expect(match.author, '刘慈欣');
      expect(
        (match.isbn, match.publisher, match.pages, match.cover),
        ('', '', null, null),
      );
    }
    expect(parseBookLookup('刘慈欣', {'docs': <Object>[]}), isEmpty);
  });

  test(
    'normalised ISBN queries retain edition-specific publication fields',
    () {
      const input = ' ISBN-13：978-0-441-17271-9 ';
      final uri = bookLookupUri(input);
      expect(uri.scheme, 'https');
      expect(uri.host, 'openlibrary.org');
      expect(uri.path, '/api/books');
      expect(uri.queryParameters, {
        'bibkeys': 'ISBN:9780441172719',
        'format': 'json',
        'jscmd': 'data',
      });
      final book = parseBookLookup(input, {
        'ISBN:9780441172719': {
          'title': 'Dune',
          'authors': [
            {'name': 'Frank Herbert'},
          ],
          'publishers': [
            {'name': 'Ace'},
          ],
          'number_of_pages': 896,
          'cover': {'large': 'https://covers.openlibrary.org/b/id/123-L.jpg'},
        },
      }).single;
      expect(
        (book.title, book.author, book.isbn, book.publisher, book.pages),
        ('Dune', 'Frank Herbert', '9780441172719', 'Ace', 896),
      );
      expect(
        book.cover?.toString(),
        'https://covers.openlibrary.org/b/id/123-L.jpg',
      );
      expect(parseBookLookup(input, {}), isEmpty);
    },
  );
}
