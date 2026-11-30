import 'dart:convert';

import 'book_store.dart';

enum BookFacet {
  shelf('书架'),
  tags('标签'),
  series('套装'),
  source('来源'),
  category('类别'),
  author('作者'),
  publisher('出版社');

  const BookFacet(this.label);
  final String label;

  List<String> valuesFor(Book b) => switch (this) {
    BookFacet.tags => b.tags,
    BookFacet.shelf => [b.shelf],
    BookFacet.series => [b.series],
    BookFacet.source => [b.source],
    BookFacet.category => [b.category],
    BookFacet.author => [b.author],
    BookFacet.publisher => [b.publisher],
  };
}

class BookCatalog {
  BookCatalog(this.store) {
    store.db.execute('''CREATE TABLE IF NOT EXISTS book_group (
      kind TEXT NOT NULL, name TEXT NOT NULL, PRIMARY KEY(kind, name)
    )''');
  }
  final BookStore store;

  bool? coverView({required bool mobile}) {
    final row = store.db.select('SELECT value FROM preference WHERE key=?', [
      mobile ? 'book_grid_mobile' : 'book_grid_desktop',
    ]).firstOrNull;
    return row == null ? null : row['value'] == 1;
  }

  void saveCoverView({required bool mobile, required bool grid}) {
    store.db.execute(
      'INSERT INTO preference(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
      [mobile ? 'book_grid_mobile' : 'book_grid_desktop', grid ? 1 : 0],
    );
  }

  Map<int, DateTime> lastReadDates() => {
    for (final row in store.db.select(
      '''SELECT r.book_id, MAX(e.read_at) AS latest
      FROM book_record e JOIN book_round r ON r.id=e.round_id GROUP BY r.book_id''',
    ))
      row['book_id'] as int: DateTime.parse(row['latest'] as String),
  };

  Map<int, int> noteCounts() => {
    for (final row in store.db.select(
      'SELECT work_id, COUNT(*) AS total FROM book_note GROUP BY work_id',
    ))
      row['work_id'] as int: row['total'] as int,
  };

  List<String> names(BookFacet facet, List<Book> books) {
    final names = {
      for (final row in store.db.select(
        'SELECT name FROM book_group WHERE kind=?',
        [facet.name],
      ))
        row['name'] as String,
      for (final book in books) ...facet.valuesFor(book),
    }..remove('');
    return names.toList()..sort();
  }

  void add(BookFacet facet, String name) {
    final text = name.trim();
    if (text.isEmpty) throw const FormatException('名称不能为空');
    store.db.execute(
      'INSERT OR IGNORE INTO book_group(kind,name) VALUES(?,?)',
      [facet.name, text],
    );
  }

  void _transaction(void Function() body) {
    store.db.execute('SAVEPOINT organize_books');
    try {
      body();
      store.db.execute('RELEASE organize_books');
    } catch (_) {
      store.db.execute('ROLLBACK TO organize_books');
      store.db.execute('RELEASE organize_books');
      rethrow;
    }
  }

  void _setTags(int id, Iterable<String> tags) {
    store.db.execute('UPDATE book_detail SET tags=? WHERE book_id=?', [
      jsonEncode(tags.where((tag) => tag.isNotEmpty).toSet().toList()),
      id,
    ]);
  }

  /// Renaming to an existing name merges its assignments. Removing a group
  /// only removes this association from books, preserving all reading data.
  void rename(BookFacet facet, String oldName, String? newName) {
    final replacement = newName?.trim() ?? '';
    if (oldName.isEmpty || (newName != null && replacement.isEmpty)) {
      throw const FormatException('请输入名称');
    }
    if (oldName == replacement) return;
    _transaction(() {
      if (replacement.isNotEmpty) add(facet, replacement);
      if (facet == BookFacet.tags) {
        for (final book in store.books(includeCovers: false)) {
          if (book.tags.contains(oldName)) {
            _setTags(
              book.id,
              book.tags.map((tag) => tag == oldName ? replacement : tag),
            );
          }
        }
      } else {
        store.db.execute(
          'UPDATE book_detail SET ${facet.name}=? WHERE ${facet.name}=?',
          [replacement, oldName],
        );
      }
      store.db.execute('DELETE FROM book_group WHERE kind=? AND name=?', [
        facet.name,
        oldName,
      ]);
    });
  }

  /// Apply only the membership changes from the picker. Other categories
  /// and the order of existing tags are preserved.
  void setMembers(
    BookFacet facet,
    String name,
    Set<int> was,
    Set<int> selected,
  ) {
    _transaction(() {
      add(facet, name);
      for (final id in {
        ...selected.difference(was),
        ...was.difference(selected),
      }) {
        final assign = selected.contains(id);
        if (facet == BookFacet.tags) {
          final tags = store
              .book(id, includeCover: false)
              .tags
              .where((tag) => tag != name);
          _setTags(id, [...tags, if (assign) name]);
        } else if (assign) {
          store.db.execute(
            'UPDATE book_detail SET ${facet.name}=? WHERE book_id=?',
            [name, id],
          );
        } else {
          store.db.execute(
            "UPDATE book_detail SET ${facet.name}='' WHERE book_id=? AND ${facet.name}=?",
            [id, name],
          );
        }
      }
    });
  }

  int copyVolume(Book original, String title, {required int start, int? end}) {
    if (original.series.isEmpty ||
        title.trim().isEmpty ||
        start < 0 ||
        (end != null && end <= start)) {
      throw const FormatException('请输入分册书名，并检查起止位置。');
    }
    return store.saveBook(
      title: title,
      author: original.author,
      publisher: original.publisher,
      series: original.series,
      shelf: original.shelf,
      category: original.category,
      tags: original.tags,
      source: original.source,
      cover: original.cover ?? store.book(original.id).cover,
      unit: original.unit,
      status: BookStatus.wanted,
      startPage: original.unit == BookUnit.percent ? 0 : start,
      totalPages: original.unit == BookUnit.pages ? end : null,
      totalLocations: original.unit == BookUnit.location ? end : null,
    );
  }
}
