import 'package:flutter_test/flutter_test.dart';
import 'package:record_everything/books/book_lookup.dart';

void main() {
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
      expect(edition.cover, isNull);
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
