import 'dart:convert';

import 'book_lookup.dart';
import 'book_store.dart';

const _headers = [
  '书名',
  '作者',
  'ISBN',
  '出版社',
  '阅读状态',
  '进度单位',
  '总页数',
  '总位置',
  '字数',
  '书架',
  '标签',
  '来源',
  '类别',
  '套装',
  '起始页',
  '备注',
];

class BookListPreview {
  BookListPreview(this.rows, this.duplicates, this.errors);
  final List<Map<String, String>> rows;
  final int duplicates;
  final List<String> errors;
}

class BookListTransfer {
  BookListTransfer(this.store);
  final BookStore store;

  List<List<String>> exportRows() => [
    _headers,
    for (final b in store.books(includeCovers: false))
      [
        b.title,
        b.author,
        b.isbn,
        b.publisher,
        b.status.label,
        b.unit.label,
        '${b.totalPages ?? ''}',
        '${b.totalLocations ?? ''}',
        '${b.wordCount ?? ''}',
        b.shelf,
        jsonEncode(b.tags),
        b.source,
        b.category,
        b.series,
        '${b.startPage}',
        b.note,
      ],
  ];

  static const _aliases = {
    '书名': '书名',
    '名称': '书名',
    '作品名称': '书名',
    '书籍名称': '书名',
    '标题': '书名',
    'title': '书名',
    'booktitle': '书名',
    'author': '作者',
    'authors': '作者',
    'isbn13': 'ISBN',
    'isbn': 'ISBN',
    '书号': 'ISBN',
    'publisher': '出版社',
    '出版': '出版社',
    '出版方': '出版社',
    'status': '阅读状态',
    '状态': '阅读状态',
    '我的阅读状态': '阅读状态',
    '页数': '总页数',
    'pages': '总页数',
    '位置数': '总位置',
    '总位置数': '总位置',
    '总字数': '字数',
    '我的标签': '标签',
    'tags': '标签',
    'tag': '标签',
    '系列': '套装',
    '套装名': '套装',
    '类型': '类别',
    '分类': '类别',
    '短评': '备注',
    '我的短评': '备注',
    'comment': '备注',
    'note': '备注',
    '书籍来源': '来源',
    '阅读单位': '进度单位',
  };
  String key(String s) => s.replaceAll(RegExp(r'[\s_\-]'), '').toLowerCase();
  String header(String s) => _aliases[key(s)] ?? s.trim();

  BookListPreview preview(List<List<String>> data) {
    final first = data.indexWhere((row) => row.map(header).contains('书名'));
    if (first < 0) {
      throw const FormatException('请在工作表第一行设置「书名」列，也支持 title 或书籍名称。');
    }
    final headers = data[first].map(header).toList();
    final known = _KnownBooks();
    for (final book in store.books(includeCovers: false)) {
      known.add(book.title, book.author, book.isbn);
    }
    final rows = <Map<String, String>>[];
    final errors = <String>[];
    var duplicates = 0;
    for (var i = first + 1; i < data.length; i++) {
      final cells = data[i];
      if (cells.every((cell) => cell.trim().isEmpty)) continue;
      final row = <String, String>{
        for (var j = 0; j < cells.length && j < headers.length; j++)
          if (_headers.contains(headers[j])) headers[j]: cells[j].trim(),
      };
      try {
        final title = row['书名'] ?? '';
        if (title.isEmpty) throw const FormatException('缺少书名');
        final rawIsbn = row['ISBN'] ?? '';
        if (RegExp(r'^\d+(\.\d+)?[eE]\+?\d+$').hasMatch(rawIsbn)) {
          final n = double.tryParse(rawIsbn);
          if (n != null &&
              n.isFinite &&
              n <= 9999999999999 &&
              n == n.truncateToDouble()) {
            row['ISBN'] = n.toInt().toString();
          }
        }
        _status(row['阅读状态']);
        final unit = _unit(row['进度单位']);
        for (final field in ['总页数', '总位置', '字数', '起始页']) {
          _number(row, field);
        }
        final limit = switch (unit) {
          BookUnit.pages => _number(row, '总页数'),
          BookUnit.location => _number(row, '总位置'),
          BookUnit.percent => null,
        };
        if (limit != null && (_number(row, '起始页') ?? 0) >= limit) {
          throw const FormatException('结束位置须大于起始位置');
        }
        _tags(row['标签']);
        if (!known.add(title, row['作者'] ?? '', row['ISBN'] ?? '')) {
          duplicates++;
        } else {
          rows.add(row);
        }
      } on FormatException catch (e) {
        errors.add('第 ${i + 1} 行 · ${e.message}');
      }
    }
    return BookListPreview(rows, duplicates, errors);
  }

  int importRows(List<List<String>> data) {
    final db = store.db;
    db.execute('SAVEPOINT import_book_list');
    try {
      final result = preview(data);
      if (result.errors.isNotEmpty) throw FormatException(result.errors.first);
      for (final row in result.rows) {
        store.saveBook(
          title: row['书名']!,
          author: row['作者'] ?? '',
          isbn: normalizeIsbn(row['ISBN'] ?? ''),
          publisher: row['出版社'] ?? '',
          status: _status(row['阅读状态']),
          unit: _unit(row['进度单位']),
          totalPages: _number(row, '总页数'),
          totalLocations: _number(row, '总位置'),
          wordCount: _number(row, '字数'),
          shelf: row['书架'] ?? '',
          tags: _tags(row['标签']),
          source: row['来源'] ?? '',
          category: row['类别'] ?? '',
          series: row['套装'] ?? '',
          startPage: _number(row, '起始页') ?? 0,
          note: row['备注'] ?? '',
        );
      }
      db.execute('RELEASE import_book_list');
      return result.rows.length;
    } catch (_) {
      db.execute('ROLLBACK TO import_book_list');
      db.execute('RELEASE import_book_list');
      rethrow;
    }
  }

  BookStatus _status(String? value) {
    final text = value?.trim() ?? '';
    for (final status in BookStatus.values) {
      if (text == status.name || text == status.label) return status;
    }
    return switch (text) {
      '' || '在读' || '正在读' || '正在阅读' => BookStatus.reading,
      '想读' || '待读' || '想看' || 'wish' => BookStatus.wanted,
      '已读' || '读过' || '读完' || '已读完' || 'collect' => BookStatus.finished,
      '弃读' || '弃书' => BookStatus.abandoned,
      '闲置' || '搁置' => BookStatus.idle,
      'do' => BookStatus.reading,
      _ => throw FormatException('无法识别阅读状态「$text」'),
    };
  }

  BookUnit _unit(String? value) {
    final text = value?.trim() ?? '';
    for (final unit in BookUnit.values) {
      if (text == unit.name || text == unit.label) return unit;
    }
    return switch (text) {
      '' || '页' || '页数' || '页码' => BookUnit.pages,
      '百分比' || '%' => BookUnit.percent,
      '位置' || '位置数' => BookUnit.location,
      _ => throw FormatException('无法识别进度单位「$text」'),
    };
  }

  int? _number(Map<String, String> row, String field) {
    final text = row[field] ?? '';
    if (text.isEmpty) return null;
    final number = num.tryParse(text);
    if (number == null ||
        !number.isFinite ||
        number > 9007199254740991 ||
        number != number.truncateToDouble() ||
        number < (field == '起始页' ? 0 : 1)) {
      throw FormatException('$field 的数值无效');
    }
    return number.toInt();
  }

  List<String> _tags(String? value) {
    if (value == null || value.isEmpty) return [];
    if (value.startsWith('[') && value.endsWith(']')) {
      try {
        final tags = jsonDecode(value);
        if (tags is List && tags.every((v) => v is String)) {
          return tags.cast<String>();
        }
      } on FormatException {
        // Fall through to plain tag splitting for bracketed tag labels like "[科幻]".
      }
    }
    return value
        .split(RegExp(r'[,，;；、|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
  }
}

class _KnownBooks {
  final isbns = <String>{};
  final titles = <String, Set<String>>{};
  bool add(String title, String author, String isbn) {
    final code = normalizeIsbn(isbn);
    final identity = jsonEncode([
      title.trim().toLowerCase(),
      author.trim().toLowerCase(),
    ]);
    final editions = titles.putIfAbsent(identity, () => {});
    final duplicate =
        (code.isNotEmpty && isbns.contains(code)) ||
        (editions.isNotEmpty && (code.isEmpty || editions.contains('')));
    if (duplicate) return false;
    if (code.isNotEmpty) isbns.add(code);
    editions.add(code);
    return true;
  }
}
