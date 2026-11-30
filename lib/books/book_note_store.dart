import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

enum BookNoteKind {
  excerpt('书摘'),
  thought('想法'),
  review('书评');

  const BookNoteKind(this.label);
  final String label;
}

String noteDay(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class BookNote {
  BookNote({
    this.id,
    required this.bookId,
    this.bookTitle = '',
    this.kind = BookNoteKind.excerpt,
    required this.body,
    this.comment = '',
    this.page,
    this.chapter = '',
    required this.date,
    this.tags = const [],
    this.rating,
    this.favorite = false,
  });

  final int? id;
  final int bookId;
  final String bookTitle;
  final BookNoteKind kind;
  final String body;
  final String comment;
  final int? page;
  final String chapter;
  final DateTime date;
  final List<String> tags;

  /// Half-star units, from 1 (half a star) to 10 (five stars).
  final int? rating;
  final bool favorite;

  String get location => [
    if (chapter.isNotEmpty) chapter,
    if (page != null) '第 $page 页',
  ].join(' · ');
}

class BookNotes {
  BookNotes(this.db);

  final Database db;

  Map<BookNoteKind, int> counts(int bookId) => {
    for (final kind in BookNoteKind.values) kind: 0,
    for (final row in db.select(
      'SELECT kind,COUNT(*) AS count FROM book_note WHERE work_id=? GROUP BY kind',
      [bookId],
    ))
      BookNoteKind.values.byName(row['kind'] as String): row['count'] as int,
  };

  static void ensureSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS book_note (
        id INTEGER PRIMARY KEY,
        work_id INTEGER NOT NULL REFERENCES book_detail(book_id) ON DELETE CASCADE,
        kind TEXT NOT NULL CHECK (kind IN ('excerpt','thought','review')),
        body TEXT NOT NULL CHECK (length(trim(body)) > 0),
        comment TEXT NOT NULL DEFAULT '',
        page INTEGER CHECK (page > 0),
        chapter TEXT NOT NULL DEFAULT '',
        written_on TEXT NOT NULL,
        tags TEXT NOT NULL DEFAULT '[]',
        rating INTEGER CHECK (rating BETWEEN 1 AND 10),
        favorite INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0,1))
      );
      CREATE INDEX IF NOT EXISTS book_note_work_day
      ON book_note(work_id, written_on DESC, id DESC);
      CREATE TABLE IF NOT EXISTS book_note_review_state (
        scope INTEGER NOT NULL CHECK(scope >= 0),
        quiz INTEGER NOT NULL CHECK(quiz IN (0,1)),
        day TEXT NOT NULL,
        payload TEXT NOT NULL,
        PRIMARY KEY(scope,quiz)
      );
      CREATE TRIGGER IF NOT EXISTS clear_book_note_review_scope
      AFTER DELETE ON book_detail BEGIN
        DELETE FROM book_note_review_state WHERE scope=OLD.book_id;
      END;
    ''');
  }

  ({String day, Map<String, dynamic> data})? reviewState(
    int? bookId,
    bool quiz,
  ) {
    final row = db.select(
      'SELECT day,payload FROM book_note_review_state WHERE scope=? AND quiz=?',
      [bookId ?? 0, quiz ? 1 : 0],
    ).firstOrNull;
    if (row == null) return null;
    return (
      day: row['day'] as String,
      data: decodeReviewPayload(row['payload'] as String),
    );
  }

  static Map<String, dynamic> decodeReviewPayload(String payload) {
    final data = jsonDecode(payload);
    if (data is! Map<String, dynamic>) throw const FormatException('回顾进度格式错误。');
    for (final key in ['bookIds', 'cards']) {
      final ids = data[key];
      if (ids != null &&
          (ids is! List || !ids.every((v) => v is int && v > 0))) {
        throw const FormatException('回顾条目编号无效。');
      }
    }
    for (final key in ['include', 'exclude']) {
      final tags = data[key];
      if (tags != null && (tags is! List || !tags.every((v) => v is String))) {
        throw const FormatException('回顾标签无效。');
      }
    }
    for (final key in ['index', 'known']) {
      if (data[key] != null && (data[key] is! int || (data[key] as int) < 0)) {
        throw const FormatException('回顾进度数值无效。');
      }
    }
    if (data['answer'] != null && data['answer'] is! String ||
        data['revealed'] != null && data['revealed'] is! bool) {
      throw const FormatException('回顾答案格式错误。');
    }
    return data;
  }

  void saveReviewState(
    int? bookId,
    bool quiz,
    DateTime day,
    Map<String, dynamic> data,
  ) {
    db.execute(
      'INSERT INTO book_note_review_state(scope,quiz,day,payload) VALUES(?,?,?,?) ON CONFLICT(scope,quiz) DO UPDATE SET day=excluded.day,payload=excluded.payload',
      [bookId ?? 0, quiz ? 1 : 0, noteDay(day), jsonEncode(data)],
    );
  }

  Map<int, String> get titles => {
    for (final row in db.select(
      'SELECT b.book_id, w.title FROM book_detail b JOIN work w ON w.id=b.book_id ORDER BY w.title, w.id',
    ))
      row['book_id'] as int: row['title'] as String,
  };

  List<BookNote> list({
    int? bookId,
    BookNoteKind? kind,
    String query = '',
    bool favorites = false,
  }) {
    final clauses = <String>[];
    final args = <Object?>[];
    if (bookId != null) {
      clauses.add('n.work_id = ?');
      args.add(bookId);
    }
    if (kind != null) {
      clauses.add('n.kind = ?');
      args.add(kind.name);
    }
    if (favorites) clauses.add('n.favorite = 1');
    final terms = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty);
    final rows = db.select('''
      SELECT n.*, w.title FROM book_note n JOIN work w ON w.id=n.work_id
      ${clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}'}
      ORDER BY n.written_on DESC, n.id DESC
    ''', args);
    return [for (final row in rows) _read(row)].where((note) {
      if (terms.isEmpty) return true;
      final text = [
        note.bookTitle,
        note.body,
        note.comment,
        note.location,
        noteDay(note.date),
        ...note.tags,
      ].join('\n').toLowerCase();
      return terms.every(text.contains);
    }).toList();
  }

  BookNote _read(Row row) => BookNote(
    id: row['id'] as int,
    bookId: row['work_id'] as int,
    bookTitle: row['title'] as String,
    kind: BookNoteKind.values.byName(row['kind'] as String),
    body: row['body'] as String,
    comment: row['comment'] as String,
    page: row['page'] as int?,
    chapter: row['chapter'] as String,
    date: DateTime.parse(row['written_on'] as String),
    tags: (jsonDecode(row['tags'] as String) as List).cast<String>(),
    rating: row['rating'] as int?,
    favorite: row['favorite'] == 1,
  );

  int save(BookNote note) {
    final body = note.body.trim();
    if (body.isEmpty) throw const FormatException('请填写笔记内容。');
    if (note.page != null && note.page! < 1) {
      throw const FormatException('页码须为正整数。');
    }
    if (note.rating != null && (note.rating! < 1 || note.rating! > 10)) {
      throw const FormatException('评分范围是半星到五星。');
    }
    final args = [
      note.bookId,
      note.kind.name,
      body,
      note.comment.trim(),
      note.page,
      note.chapter.trim(),
      noteDay(note.date),
      jsonEncode(normalizeNoteTags(note.tags)),
      note.rating,
      note.favorite ? 1 : 0,
    ];
    if (note.id == null) {
      db.execute(
        'INSERT INTO book_note(work_id,kind,body,comment,page,chapter,written_on,tags,rating,favorite) VALUES(?,?,?,?,?,?,?,?,?,?)',
        args,
      );
      return db.lastInsertRowId;
    }
    db.execute(
      'UPDATE book_note SET work_id=?,kind=?,body=?,comment=?,page=?,chapter=?,written_on=?,tags=?,rating=?,favorite=? WHERE id=?',
      [...args, note.id],
    );
    if (db.updatedRows == 0) throw const FormatException('此笔记已删除。');
    return note.id!;
  }

  void remove(int id) => db.execute('DELETE FROM book_note WHERE id=?', [id]);

  void toggleFavorite(int id) =>
      db.execute('UPDATE book_note SET favorite=1-favorite WHERE id=?', [id]);

  /// Deduplicate against this batch and existing notes. The original entry's
  /// date, tags and favorite state survive a repeated import.
  ({int added, int duplicate}) importNotes(Iterable<BookNote> notes) {
    var added = 0;
    var duplicate = 0;
    db.execute('SAVEPOINT import_book_notes');
    try {
      for (final note in notes) {
        final rows = db.select(
          'SELECT id FROM book_note WHERE work_id=? AND kind=? AND body=? AND comment=? AND page IS ? AND chapter=? LIMIT 1',
          [
            note.bookId,
            note.kind.name,
            note.body.trim(),
            note.comment.trim(),
            note.page,
            note.chapter.trim(),
          ],
        );
        if (rows.isNotEmpty) {
          duplicate++;
        } else {
          save(note);
          added++;
        }
      }
      db.execute('RELEASE import_book_notes');
      return (added: added, duplicate: duplicate);
    } catch (_) {
      db.execute('ROLLBACK TO import_book_notes');
      db.execute('RELEASE import_book_notes');
      rethrow;
    }
  }

  static List<BookNote> daily(
    Iterable<BookNote> notes, {
    required DateTime day,
    int limit = 8,
    int months = 0,
    Set<int> bookIds = const {},
    Set<String> includeTags = const {},
    Set<String> excludeTags = const {},
  }) {
    final end = DateTime(day.year, day.month, day.day);
    final boundary = DateTime(day.year, day.month - months, 1);
    final start = months == 0
        ? null
        : DateTime(
            boundary.year,
            boundary.month,
            min(day.day, DateTime(boundary.year, boundary.month + 1, 0).day),
          );
    final pool =
        notes
            .where(
              (note) =>
                  note.kind == BookNoteKind.excerpt &&
                  !note.date.isAfter(end) &&
                  (start == null || !note.date.isBefore(start)) &&
                  (bookIds.isEmpty || bookIds.contains(note.bookId)) &&
                  (includeTags.isEmpty ||
                      note.tags.any(includeTags.contains)) &&
                  !note.tags.any(excludeTags.contains),
            )
            .toList()
          ..sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0))
          ..shuffle(Random(day.year * 10000 + day.month * 100 + day.day));
    return pool.take(limit).toList();
  }
}

List<String> normalizeNoteTags(Iterable<String> tags) =>
    tags.map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList();
