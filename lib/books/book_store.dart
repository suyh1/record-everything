import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../library.dart';
import 'book_note_store.dart';

enum BookStatus {
  reading('正在读'),
  wanted('想读'),
  finished('已读'),
  abandoned('弃读'),
  idle('闲置');

  const BookStatus(this.label);
  final String label;
}

enum BookUnit {
  pages('页码'),
  percent('百分比'),
  location('位置');

  const BookUnit(this.label);
  final String label;
}

class Book {
  Book._(Row row)
    : id = row['book_id'] as int,
      title = row['title'] as String,
      note = row['note'] as String,
      author = row['author'] as String,
      isbn = row['isbn'] as String,
      publisher = row['publisher'] as String,
      totalPages = row['total_pages'] as int?,
      totalLocations = row['total_locations'] as int?,
      wordCount = row['word_count'] as int?,
      status = BookStatus.values.byName(row['status'] as String),
      unit = BookUnit.values.byName(row['unit'] as String),
      shelf = row['shelf'] as String,
      category = row['category'] as String,
      series = row['series'] as String,
      startPage = row['start_page'] as int,
      source = row['source'] as String,
      cover = row['cover'] as Uint8List?,
      createdAt = DateTime.tryParse(row['created_at'] as String),
      tags = List<String>.unmodifiable(
        (jsonDecode(row['tags'] as String) as List).cast<String>(),
      );

  final int id, startPage;
  final String title,
      note,
      author,
      isbn,
      publisher,
      shelf,
      source,
      category,
      series;
  final int? totalPages, totalLocations, wordCount;
  final BookStatus status;
  final BookUnit unit;
  final List<String> tags;
  final Uint8List? cover;
  final DateTime? createdAt;

  double get firstPosition =>
      unit == BookUnit.percent ? 0 : startPage.toDouble();
  double? get lastPosition => switch (unit) {
    BookUnit.percent => 100,
    BookUnit.location => totalLocations?.toDouble(),
    BookUnit.pages => totalPages?.toDouble(),
  };
}

class ReadingRound {
  ReadingRound._(Row row)
    : id = row['id'] as int,
      bookId = row['book_id'] as int,
      number = row['number'] as int,
      startedAt = _optionalDate(row['started_at']),
      finishedAt = _optionalDate(row['finished_at']),
      revertedFinish = _optionalDate(row['reverted_finish']),
      markedOnly = row['marked_finished'] != null;
  final int id, bookId, number;
  final DateTime? startedAt, finishedAt, revertedFinish;
  final bool markedOnly;
}

typedef ReadingSpan = ({DateTime start, DateTime end});

class ReadingRecord {
  ReadingRecord._(Row row)
    : id = row['id'] as int,
      bookId = row['book_id'] as int,
      roundId = row['round_id'] as int,
      date = DateTime.parse(row['read_at'] as String),
      start = (row['start_pos'] as num?)?.toDouble(),
      end = (row['end_pos'] as num?)?.toDouble(),
      _startFraction = (row['start_fraction'] as num?)?.toDouble(),
      _endFraction = (row['end_fraction'] as num?)?.toDouble(),
      seconds = row['seconds'] as int,
      note = row['note'] as String,
      finished = row['finished'] == 1,
      estimated = row['estimated'] == 1,
      _reverted = row['reverted'] == 1,
      _spans = row['spans'] as String?;

  final int id, bookId, roundId, seconds;
  final DateTime date;
  final double? start, end;
  final double? _startFraction, _endFraction;
  final String note;
  final bool finished, estimated, _reverted;
  final String? _spans;

  double? fractionOf(Book book) {
    if (_startFraction != null && _endFraction != null) {
      return _endFraction - _startFraction;
    }
    final maximum = book.lastPosition;
    if (start == null || end == null || maximum == null) return null;
    return (end! - start!) / (maximum - book.firstPosition);
  }

  List<ReadingSpan> get spans {
    if (_spans == null) {
      return [(start: date, end: date.add(Duration(seconds: seconds)))];
    }
    return [
      for (final pair in jsonDecode(_spans) as List)
        (
          start: DateTime.parse(pair[0] as String).toLocal(),
          end: DateTime.parse(pair[1] as String).toLocal(),
        ),
    ];
  }
}

class ReadingProgress {
  const ReadingProgress({
    required this.current,
    required this.covered,
    required this.fraction,
    required this.seconds,
    required this.count,
    required this.ranges,
  });
  final double current, covered;
  final double? fraction;
  final int seconds, count;
  final List<({double start, double end})> ranges;
}

class ReadingTimer {
  ReadingTimer._(Row row, this._clock)
    : bookId = row['book_id'] as int,
      roundId = row['round_id'] as int,
      startedAt = DateTime.fromMillisecondsSinceEpoch(row['started_ms'] as int),
      _runningSince = row['running_ms'] as int?,
      _intervals = (jsonDecode(row['intervals'] as String) as List)
          .map((pair) => (start: pair[0] as int, end: pair[1] as int))
          .toList();
  final int bookId, roundId;
  final DateTime startedAt;
  final DateTime Function() _clock;
  final int? _runningSince;
  final List<({int start, int end})> _intervals;
  bool get running => _runningSince != null;
  List<({int start, int end})> _segments(DateTime now) => [
    ..._intervals,
    if (_runningSince case final int start)
      (start: start, end: math.max(start, now.millisecondsSinceEpoch)),
  ];
  Duration elapsed([DateTime? now]) => Duration(
    milliseconds: _segments(now ?? _clock())
        .fold<int>(0, (sum, span) => sum + span.end - span.start),
  );
}

DateTime? _optionalDate(Object? value) =>
    value == null ? null : DateTime.parse(value as String);
String _stamp(DateTime date) => date.toLocal().toIso8601String();

class BookStore {
  BookStore(this.library, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    db.execute('PRAGMA foreign_keys = ON');
    transaction(() {
      db.execute(_schema);
      if (db.userVersion < 1) {
        // Unversioned databases from the original library contain only work
        // and preference. Early book prototypes may also contain these tables.
        _addMissingColumns('book_round', const {
          'finished_override': 'TEXT',
          'reverted_finish': 'TEXT',
        });
        _addMissingColumns('book_record', const {
          'start_fraction': 'REAL',
          'end_fraction': 'REAL',
          'reverted': 'INTEGER NOT NULL DEFAULT 0 CHECK(reverted IN (0,1))',
        });
        db.userVersion = 1;
      }
      if (db.userVersion < 2) {
        _addMissingColumns('book_record', const {
          'estimated': 'INTEGER NOT NULL DEFAULT 0 CHECK(estimated IN (0,1))',
        });
        db.userVersion = 2;
      }
      db.execute("""
        -- The original work table did not record when a title was added.
        INSERT INTO book_detail(book_id,created_at)
        SELECT id,'' FROM work WHERE medium='book' AND id NOT IN (SELECT book_id FROM book_detail);
        INSERT INTO book_round(book_id, number)
        SELECT book_id, 1 FROM book_detail d WHERE NOT EXISTS (SELECT 1 FROM book_round r WHERE r.book_id=d.book_id);
      """);
      BookNotes.ensureSchema(db);
    });
  }
  final Library library;
  final DateTime Function() _clock;
  Database get db => library.db;

  void _addMissingColumns(String table, Map<String, String> definitions) {
    final columns = db
        .select('PRAGMA table_info($table)')
        .map((row) => row['name'])
        .toSet();
    for (final column in definitions.entries) {
      if (!columns.contains(column.key)) {
        db.execute(
          'ALTER TABLE $table ADD COLUMN ${column.key} ${column.value}',
        );
      }
    }
  }

  // SAVEPOINT also composes with multi-book imports and backup restoration.
  T transaction<T>(T Function() action) {
    db.execute('SAVEPOINT book_change');
    try {
      final value = action();
      db.execute('RELEASE book_change');
      return value;
    } catch (_) {
      db.execute('ROLLBACK TO book_change');
      db.execute('RELEASE book_change');
      rethrow;
    }
  }

  static const _schema = """
    CREATE TABLE IF NOT EXISTS book_detail (
      book_id INTEGER PRIMARY KEY REFERENCES work(id) ON DELETE CASCADE,
      author TEXT NOT NULL DEFAULT '', isbn TEXT NOT NULL DEFAULT '', publisher TEXT NOT NULL DEFAULT '',
      total_pages INTEGER CHECK(total_pages>0), total_locations INTEGER CHECK(total_locations>0),
      word_count INTEGER CHECK(word_count>0),
      status TEXT NOT NULL DEFAULT 'reading' CHECK(status IN ('reading','wanted','finished','abandoned','idle')),
      unit TEXT NOT NULL DEFAULT 'pages' CHECK(unit IN ('pages','percent','location')),
      series TEXT NOT NULL DEFAULT '', start_page INTEGER NOT NULL DEFAULT 0 CHECK(start_page>=0),
      category TEXT NOT NULL DEFAULT '', shelf TEXT NOT NULL DEFAULT '', source TEXT NOT NULL DEFAULT '',
      tags TEXT NOT NULL DEFAULT '[]' CHECK(json_valid(tags) AND json_type(tags)='array'),
      cover BLOB, created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f','now','localtime'))
    );
    CREATE TABLE IF NOT EXISTS book_round (
      id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL REFERENCES book_detail(book_id) ON DELETE CASCADE,
      number INTEGER NOT NULL CHECK(number>=1), marked_finished TEXT, finished_override TEXT, reverted_finish TEXT, UNIQUE(book_id,number), UNIQUE(book_id,id)
    );
    CREATE TABLE IF NOT EXISTS book_record (
      id INTEGER PRIMARY KEY, round_id INTEGER NOT NULL REFERENCES book_round(id) ON DELETE CASCADE,
      read_at TEXT NOT NULL, start_pos REAL, end_pos REAL, start_fraction REAL, end_fraction REAL,
      seconds INTEGER NOT NULL CHECK(seconds>=0), note TEXT NOT NULL DEFAULT '',
      estimated INTEGER NOT NULL DEFAULT 0 CHECK(estimated IN (0,1)),
      finished INTEGER NOT NULL DEFAULT 0 CHECK(finished IN (0,1)), reverted INTEGER NOT NULL DEFAULT 0 CHECK(reverted IN (0,1)), spans TEXT,
      CHECK((start_fraction IS NULL AND end_fraction IS NULL) OR
        (start_fraction IS NOT NULL AND end_fraction IS NOT NULL AND
         start_fraction BETWEEN 0 AND 1 AND end_fraction BETWEEN start_fraction AND 1)),
      CHECK((start_pos IS NULL AND end_pos IS NULL) OR
        (start_pos IS NOT NULL AND end_pos IS NOT NULL AND start_pos>=0 AND end_pos>=start_pos))
    );
    CREATE INDEX IF NOT EXISTS book_record_round_date ON book_record(round_id,read_at DESC,id DESC);
    CREATE TABLE IF NOT EXISTS book_timer (
      id INTEGER PRIMARY KEY CHECK(id=1), book_id INTEGER NOT NULL, round_id INTEGER NOT NULL,
      started_ms INTEGER NOT NULL, running_ms INTEGER, intervals TEXT NOT NULL DEFAULT '[]',
      FOREIGN KEY(book_id,round_id) REFERENCES book_round(book_id,id) ON DELETE CASCADE
    );
    CREATE TRIGGER IF NOT EXISTS book_details_for_new_work AFTER INSERT ON work WHEN NEW.medium='book'
    BEGIN INSERT INTO book_detail(book_id) VALUES(NEW.id); END;
    CREATE TRIGGER IF NOT EXISTS book_round_for_new_detail AFTER INSERT ON book_detail
    BEGIN INSERT INTO book_round(book_id,number) VALUES(NEW.book_id,1); END;
    CREATE TRIGGER IF NOT EXISTS book_details_for_conversion AFTER UPDATE OF medium ON work
    WHEN NEW.medium='book' AND OLD.medium!='book'
    BEGIN INSERT OR IGNORE INTO book_detail(book_id) VALUES(NEW.id); END;
    CREATE TRIGGER IF NOT EXISTS book_clean_conversion AFTER UPDATE OF medium ON work
    WHEN OLD.medium='book' AND NEW.medium!='book'
    BEGIN DELETE FROM book_detail WHERE book_id=NEW.id; END;
  """;

  static String _bookQuery(bool includeCover) =>
      """
    SELECT w.title,w.note,d.book_id,d.author,d.isbn,d.publisher,d.total_pages,d.total_locations,
      d.word_count,d.status,d.unit,d.series,d.start_page,d.category,d.shelf,d.source,d.tags,d.created_at,
      ${includeCover ? 'd.cover' : 'NULL'} AS cover
    FROM book_detail d JOIN work w ON w.id=d.book_id AND w.medium='book'
  """;
  List<Book> books({bool includeCovers = true}) => db
      .select('${_bookQuery(includeCovers)} ORDER BY d.book_id DESC')
      .map(Book._)
      .toList();
  Book book(int id, {bool includeCover = true}) {
    final row = db.select('${_bookQuery(includeCover)} WHERE d.book_id=?', [
      id,
    ]).firstOrNull;
    if (row == null) throw StateError('找不到这本书。');
    return Book._(row);
  }

  int saveBook({
    int? id,
    required String title,
    String note = '',
    String author = '',
    String isbn = '',
    String publisher = '',
    int? totalPages,
    int? totalLocations,
    int? wordCount,
    BookStatus status = BookStatus.reading,
    BookUnit unit = BookUnit.pages,
    String shelf = '',
    String category = '',
    String series = '',
    int startPage = 0,
    List<String> tags = const [],
    String source = '',
    Uint8List? cover,
  }) {
    if (title.trim().isEmpty) throw const FormatException('请输入书名。');
    if (startPage < 0 ||
        [
          totalPages,
          totalLocations,
          wordCount,
        ].whereType<int>().any((n) => n <= 0)) {
      throw const FormatException('起始位置不得小于零；总位置和字数应大于零。');
    }
    final low = unit == BookUnit.percent ? 0.0 : startPage.toDouble();
    final high = switch (unit) {
      BookUnit.percent => 100.0,
      BookUnit.pages => totalPages?.toDouble(),
      BookUnit.location => totalLocations?.toDouble(),
    };
    if (high != null && low >= high) {
      throw const FormatException('结束位置须大于起始位置。');
    }
    return transaction(() {
      final old = id == null ? null : book(id, includeCover: false);
      library.save(Medium.book, title, note, id: id);
      final bookId = id ?? db.lastInsertRowId;
      if (old == null) {
        db.execute('UPDATE book_detail SET created_at=? WHERE book_id=?', [
          _stamp(_clock()),
          bookId,
        ]);
      }
      if (old != null &&
          (old.unit != unit ||
              old.firstPosition != low ||
              old.lastPosition != high)) {
        _validatePositions(old, unit, low, high);
      }
      db.execute(
        """UPDATE book_detail SET author=?,isbn=?,publisher=?,total_pages=?,total_locations=?,word_count=?,
        unit=?,shelf=?,category=?,series=?,start_page=?,tags=?,source=?,cover=? WHERE book_id=?""",
        [
          author.trim(),
          isbn.trim(),
          publisher.trim(),
          totalPages,
          totalLocations,
          wordCount,
          unit.name,
          shelf.trim(),
          category.trim(),
          series.trim(),
          startPage,
          jsonEncode(
            tags
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toSet()
                .toList(),
          ),
          source.trim(),
          cover,
          bookId,
        ],
      );
      if ((old?.status ?? BookStatus.reading) != status) {
        setStatus(bookId, status);
      }
      return bookId;
    });
  }

  void _validatePositions(Book old, BookUnit unit, double low, double? high) {
    final existing = db.select(
      """
      SELECT e.id,e.start_pos,e.end_pos,e.start_fraction,e.end_fraction
      FROM book_record e JOIN book_round r ON e.round_id=r.id
      WHERE r.book_id=? AND e.start_pos IS NOT NULL
    """,
      [old.id],
    );
    if (existing.isEmpty) return;
    if (old.unit == unit) {
      for (final row in existing) {
        if ((row['start_pos'] as num) < low ||
            (high != null && (row['end_pos'] as num) > high)) {
          throw const FormatException('新范围未覆盖已有打卡，请先修正打卡位置。');
        }
      }
      // A corrected page count gives the original page numbers a new denominator.
      db.execute(
        'UPDATE book_record SET start_fraction=NULL,end_fraction=NULL WHERE round_id IN (SELECT id FROM book_round WHERE book_id=?)',
        [old.id],
      );
      return;
    }
    final oldHigh = old.lastPosition;
    if (oldHigh == null || high == null) {
      throw const FormatException('切换已有打卡的进度单位前，请先补齐原单位和新单位的总位置。');
    }
    final oldLength = oldHigh - old.firstPosition;
    double project(double fraction) {
      final value = low + fraction * (high - low);
      return unit == BookUnit.percent ? value : value.roundToDouble();
    }

    for (final row in existing) {
      final start =
          (row['start_fraction'] as num?)?.toDouble() ??
          ((row['start_pos'] as num) - old.firstPosition) / oldLength;
      final end =
          (row['end_fraction'] as num?)?.toDouble() ??
          ((row['end_pos'] as num) - old.firstPosition) / oldLength;
      // A page or Kindle location is shown as an integer. Keep the unrounded
      // fraction so a subsequent switch restores the source position exactly.
      db.execute(
        'UPDATE book_record SET start_pos=?,end_pos=?,start_fraction=?,end_fraction=? WHERE id=?',
        [project(start), project(end), start, end, row['id']],
      );
    }
  }

  void deleteBook(int id) => transaction(() {
    book(id, includeCover: false);
    db.execute("DELETE FROM work WHERE id=? AND medium='book'", [id]);
  });

  static const _roundQuery = """SELECT r.id,r.book_id,r.number,r.marked_finished,r.reverted_finish,min(e.read_at) AS started_at,
    coalesce(r.marked_finished,CASE WHEN max(e.finished)=1 THEN
        coalesce(r.finished_override,max(CASE WHEN e.finished=1 THEN e.read_at END)) END) AS finished_at
    FROM book_round r LEFT JOIN book_record e ON e.round_id=r.id""";
  List<ReadingRound> rounds(int bookId) => db
      .select(
        '$_roundQuery WHERE r.book_id=? GROUP BY r.id ORDER BY r.number DESC',
        [bookId],
      )
      .map(ReadingRound._)
      .toList();
  Map<int, List<ReadingRound>> allRounds() {
    final grouped = <int, List<ReadingRound>>{};
    for (final row in db.select(
      '$_roundQuery GROUP BY r.id ORDER BY r.book_id ASC, r.number DESC',
    )) {
      final round = ReadingRound._(row);
      (grouped[round.bookId] ??= []).add(round);
    }
    return grouped;
  }
  Map<int, DateTime> lastFinishedDates() => {
    for (final row in db.select(
      '''SELECT book_id, max(finished_at) AS latest
      FROM ($_roundQuery GROUP BY r.id) WHERE finished_at IS NOT NULL GROUP BY book_id''',
    ))
      row['book_id'] as int: DateTime.parse(row['latest'] as String),
  };

  int _roundId(int bookId, [int? requested]) {
    final row = requested == null
        ? db.select(
            'SELECT id FROM book_round WHERE book_id=? ORDER BY number DESC LIMIT 1',
            [bookId],
          ).firstOrNull
        : db.select('SELECT id FROM book_round WHERE book_id=? AND id=?', [
            bookId,
            requested,
          ]).firstOrNull;
    if (row == null) throw StateError('找不到这本书的阅读轮次。');
    return row['id'] as int;
  }

  void setStatus(int id, BookStatus status, {DateTime? date}) =>
      transaction(() {
        final round = rounds(id).first;
        if (status == BookStatus.finished) {
          _noTimer(id);
          if (round.revertedFinish != null) {
            if (date == null) {
              db.execute(
                'UPDATE book_record SET finished=1,reverted=0 WHERE round_id=? AND reverted=1',
                [round.id],
              );
            } else {
              db.execute(
                'UPDATE book_record SET reverted=0 WHERE round_id=? AND reverted=1',
                [round.id],
              );
            }
          }
          _finishAt(
            round.id,
            date ?? round.finishedAt ?? round.revertedFinish ?? _clock(),
          );
          db.execute('UPDATE book_round SET reverted_finish=NULL WHERE id=?', [
            round.id,
          ]);
        } else if (round.finishedAt != null) {
          db.execute(
            'UPDATE book_round SET marked_finished=NULL,finished_override=NULL,reverted_finish=? WHERE id=?',
            [_stamp(round.finishedAt!), round.id],
          );
          db.execute(
            'UPDATE book_record SET finished=0,reverted=1 WHERE round_id=? AND finished=1',
            [round.id],
          );
        }
        db.execute('UPDATE book_detail SET status=? WHERE book_id=?', [
          status.name,
          id,
        ]);
      });
  void setRoundFinishedDate(int bookId, int roundId, DateTime date) =>
      transaction(() {
        _roundId(bookId, roundId);
        if (rounds(bookId).firstWhere((r) => r.id == roundId).finishedAt ==
            null) {
          throw StateError('此轮尚未读完。');
        }
        _finishAt(roundId, date);
      });
  void _finishAt(int round, DateTime date) {
    final fromRecord = db.select(
      'SELECT id FROM book_record WHERE round_id=? AND finished=1 LIMIT 1',
      [round],
    ).isNotEmpty;
    db.execute(
      'UPDATE book_round SET marked_finished=?,finished_override=? WHERE id=?',
      [
        fromRecord ? null : _stamp(date),
        fromRecord ? _stamp(date) : null,
        round,
      ],
    );
  }

  void _noTimer(int bookId) {
    if (activeTimer?.bookId == bookId) throw StateError('请先结束或取消本书的阅读计时。');
  }

  int reread(int id) => transaction(() {
    _noTimer(id);
    final current = rounds(id).first;
    if (current.finishedAt == null) throw StateError('请先完成当前轮次。');
    db.execute('INSERT INTO book_round(book_id,number) VALUES(?,?)', [
      id,
      current.number + 1,
    ]);
    final next = db.lastInsertRowId;
    db.execute("UPDATE book_detail SET status='reading' WHERE book_id=?", [id]);
    return next;
  });
  void undoReread(int id) => transaction(() {
    _noTimer(id);
    final current = rounds(id).first;
    if (current.number <= 1 ||
        current.finishedAt != null ||
        records(roundId: current.id).isNotEmpty) {
      throw StateError('只有尚无记录的最新重读轮次可以撤销。');
    }
    db.execute('DELETE FROM book_round WHERE id=?', [current.id]);
    _syncStatus(id, _roundId(id), startReading: true);
  });
  void mergeLatestRounds(int id) => transaction(() {
    final history = rounds(id);
    if (history.length < 2) throw StateError('至少需要两个阅读轮次。');
    mergeRounds(id, history[1].id, history[0].id);
  });

  void mergeRounds(int bookId, int firstRoundId, int secondRoundId) =>
      transaction(() {
        _noTimer(bookId);
        final history = rounds(bookId);
        final first = history.where((r) => r.id == firstRoundId).firstOrNull;
        final second = history.where((r) => r.id == secondRoundId).firstOrNull;
        if (first == null ||
            second == null ||
            first.number + 1 != second.number) {
          throw StateError('请选择相邻的两遍阅读记录。');
        }
        if (first.finishedAt == null ||
            second.finishedAt == null ||
            first.markedOnly ||
            second.markedOnly) {
          throw StateError('只能合并两遍均以打卡读完的阅读记录。');
        }
        db.execute(
          'UPDATE book_record SET finished=0,reverted=0 WHERE round_id=?',
          [first.id],
        );
        db.execute('UPDATE book_record SET round_id=? WHERE round_id=?', [
          first.id,
          second.id,
        ]);
        _finishAt(first.id, second.finishedAt!);
        db.execute('DELETE FROM book_round WHERE id=?', [second.id]);
        // Move each successor into the newly free number without changing record IDs.
        for (final successor in history.reversed.where(
          (r) => r.number > second.number,
        )) {
          db.execute('UPDATE book_round SET number=? WHERE id=?', [
            successor.number - 1,
            successor.id,
          ]);
        }
        _syncStatus(bookId, first.id, startReading: true);
      });

  static const _recordQuery =
      'SELECT e.*,r.book_id FROM book_record e JOIN book_round r ON e.round_id=r.id';
  List<ReadingRecord> records({int? bookId, int? roundId}) {
    final where = [
      if (bookId != null) 'r.book_id=?',
      if (roundId != null) 'r.id=?',
    ];
    return db
        .select(
          "$_recordQuery ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY e.read_at DESC,e.id DESC",
          [?bookId, ?roundId],
        )
        .map(ReadingRecord._)
        .toList();
  }

  ReadingRecord _record(int id) {
    final row = db.select('$_recordQuery WHERE e.id=?', [id]).firstOrNull;
    if (row == null) throw StateError('这次阅读记录已不存在。');
    return ReadingRecord._(row);
  }

  ReadingProgress progress(int bookId, {int? roundId}) {
    final b = book(bookId, includeCover: false);
    final rows = records(roundId: _roundId(bookId, roundId));
    final last = b.lastPosition;
    final length = last != null && last > b.firstPosition
        ? last - b.firstPosition
        : null;
    double exact(double raw, double? fraction) =>
        fraction == null || length == null
        ? raw
        : b.firstPosition + fraction * length;
    final intervals = [
      for (final r in rows)
        if (r.start != null)
          (
            start: exact(r.start!, r._startFraction),
            end: exact(r.end!, r._endFraction),
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final ranges = <({double start, double end})>[];
    for (final r in intervals) {
      if (r.end <= r.start) continue;
      if (ranges.isEmpty || r.start > ranges.last.end) {
        ranges.add(r);
      } else if (r.end > ranges.last.end) {
        ranges.last = (start: ranges.last.start, end: r.end);
      }
    }
    final covered = ranges.fold<double>(0, (sum, r) => sum + (r.end - r.start));
    return ReadingProgress(
      current:
          rows.where((r) => r.end != null).firstOrNull?.end ?? b.firstPosition,
      covered: covered,
      fraction: length == null ? null : (covered / length).clamp(0, 1),
      seconds: rows.fold(0, (n, r) => n + r.seconds),
      count: rows.length,
      ranges: List.unmodifiable(ranges),
    );
  }

  int saveRecord({
    int? id,
    required int bookId,
    int? roundId,
    required DateTime date,
    double? start,
    double? end,
    required int seconds,
    String note = '',
    bool finished = false,
  }) => transaction(
    () => _writeRecord(
      id: id,
      bookId: bookId,
      roundId: roundId,
      date: date,
      start: start,
      end: end,
      seconds: seconds,
      note: note,
      finished: finished,
    ),
  );

  int _writeRecord({
    int? id,
    required int bookId,
    int? roundId,
    required DateTime date,
    double? start,
    double? end,
    required int seconds,
    required String note,
    required bool finished,
    String? spans,
  }) {
    final b = book(bookId, includeCover: false);
    final previous = id == null ? null : _record(id);
    if (previous != null && previous.bookId != bookId) {
      throw StateError('这条记录属于另一本书。');
    }
    final round = _roundId(bookId, roundId ?? previous?.roundId);
    if (previous != null && previous.roundId != round) {
      throw StateError('编辑记录时不可更换轮次。');
    }
    if (seconds < 0 || (start == null) != (end == null)) {
      throw const FormatException('请检查时长并同时填写起止位置。');
    }
    if (start != null && end != null) {
      if (!start.isFinite ||
          !end.isFinite ||
          start < b.firstPosition ||
          end < start ||
          (b.lastPosition != null && end > b.lastPosition!) ||
          (b.unit != BookUnit.percent &&
              (start != start.roundToDouble() || end != end.roundToDouble()))) {
        throw const FormatException('阅读区间无效，请检查单位、起始位置和结束位置。');
      }
    }
    if (seconds == 0 && start == null && !finished && note.trim().isEmpty) {
      throw const FormatException('请填写时长、进度或阅读感想。');
    }
    if (previous != null &&
        previous._spans != null &&
        previous.seconds == seconds) {
      final shift = date.toLocal().difference(previous.date);
      spans ??= shift == Duration.zero
          ? previous._spans
          : jsonEncode([
              for (final part in previous.spans)
                [
                  part.start.toUtc().add(shift).toIso8601String(),
                  part.end.toUtc().add(shift).toIso8601String(),
                ],
            ]);
    }
    final fields = [
      _stamp(date),
      start,
      end,
      seconds,
      note.trim(),
      finished ? 1 : 0,
      spans,
    ];
    final int recordId;
    if (id == null) {
      db.execute(
        'INSERT INTO book_record(read_at,start_pos,end_pos,seconds,note,finished,spans,round_id) VALUES(?,?,?,?,?,?,?,?)',
        [...fields, round],
      );
      recordId = db.lastInsertRowId;
    } else {
      db.execute(
        'UPDATE book_record SET read_at=?,start_pos=?,end_pos=?,seconds=?,note=?,finished=?,spans=? WHERE id=?',
        [...fields, id],
      );
      if (start != previous!.start || end != previous.end) {
        db.execute(
          'UPDATE book_record SET start_fraction=NULL,end_fraction=NULL,estimated=0 WHERE id=?',
          [id],
        );
      }
      recordId = id;
    }
    if (previous?.finished == true &&
        (!finished || previous!.date != date.toLocal())) {
      db.execute('UPDATE book_round SET finished_override=NULL WHERE id=?', [
        round,
      ]);
    }
    if (finished) {
      db.execute(
        'UPDATE book_round SET marked_finished=NULL,reverted_finish=NULL WHERE id=?',
        [round],
      );
      db.execute(
        'UPDATE book_record SET reverted=0 WHERE round_id=? AND reverted=1',
        [round],
      );
    }
    _syncStatus(bookId, round, startReading: id == null);
    return recordId;
  }

  void _syncStatus(int bookId, int roundId, {bool startReading = false}) {
    final latest = rounds(bookId).first;
    if (latest.id != roundId) return;
    if (latest.finishedAt != null) {
      db.execute("UPDATE book_detail SET status='finished' WHERE book_id=?", [
        bookId,
      ]);
    } else if (startReading ||
        book(bookId, includeCover: false).status == BookStatus.finished) {
      db.execute("UPDATE book_detail SET status='reading' WHERE book_id=?", [
        bookId,
      ]);
    }
  }

  void deleteRecord(int id) => transaction(() {
    final r = _record(id);
    db.execute('DELETE FROM book_record WHERE id=?', [id]);
    if (r.finished) {
      db.execute('UPDATE book_round SET finished_override=NULL WHERE id=?', [
        r.roundId,
      ]);
    }
    if (r._reverted) {
      db.execute(
        'UPDATE book_round SET reverted_finish=NULL WHERE id=? AND NOT EXISTS (SELECT 1 FROM book_record WHERE round_id=? AND reverted=1)',
        [r.roundId, r.roundId],
      );
    }
    final current = rounds(r.bookId).first;
    if (current.id != r.roundId) return;
    if (current.number > 1 &&
        current.startedAt == null &&
        current.finishedAt == null &&
        activeTimer?.roundId != current.id) {
      undoReread(r.bookId);
    } else {
      _syncStatus(r.bookId, current.id);
    }
  });

  ReadingTimer? get activeTimer {
    final row = db.select('SELECT * FROM book_timer WHERE id=1').firstOrNull;
    return row == null ? null : ReadingTimer._(row, _clock);
  }

  void startTimer(int bookId) => transaction(() {
    final existing = activeTimer;
    if (existing != null) {
      if (existing.bookId == bookId) {
        resumeTimer();
        return;
      }
      throw StateError('已有另一本书正在计时，请先结束或取消。');
    }
    final round = _roundId(bookId);
    if (rounds(bookId).first.finishedAt != null) {
      throw StateError('这本书已读完，请先开始重读。');
    }
    final now = _clock().millisecondsSinceEpoch;
    db.execute(
      'INSERT INTO book_timer(id,book_id,round_id,started_ms,running_ms) VALUES(1,?,?,?,?)',
      [bookId, round, now, now],
    );
  });
  void pauseTimer() => transaction(() {
    final t = activeTimer;
    if (t == null || !t.running) return;
    final segments = t._segments(_clock());
    db.execute('UPDATE book_timer SET running_ms=NULL,intervals=? WHERE id=1', [
      jsonEncode([
        for (final s in segments) [s.start, s.end],
      ]),
    ]);
  });
  void resumeTimer() => db.execute(
    'UPDATE book_timer SET running_ms=? WHERE id=1 AND running_ms IS NULL',
    [_clock().millisecondsSinceEpoch],
  );
  void discardTimer() => db.execute('DELETE FROM book_timer WHERE id=1');
  int finishTimer({
    required int bookId,
    required DateTime date,
    double? start,
    double? end,
    String note = '',
    bool finished = false,
  }) => transaction(() {
    final t = activeTimer;
    if (t == null || t.bookId != bookId) throw StateError('此书没有活动计时。');
    final now = _clock();
    final spans = t._segments(now);
    // Move captured clock times only when the caller deliberately backdates the reading day.
    final local = date.toLocal();
    final first = t.startedAt;
    final sameDay =
        local.year == first.year &&
        local.month == first.month &&
        local.day == first.day;
    final base = sameDay
        ? first
        : DateTime(
            local.year,
            local.month,
            local.day,
            first.hour,
            first.minute,
            first.second,
            first.millisecond,
          );
    final shift = base.difference(first);
    final seconds = t.elapsed(now).inSeconds;
    final encoded = jsonEncode([
      for (final s in spans)
        [
          DateTime.fromMillisecondsSinceEpoch(
            s.start,
            isUtc: true,
          ).add(shift).toIso8601String(),
          DateTime.fromMillisecondsSinceEpoch(
            s.end,
            isUtc: true,
          ).add(shift).toIso8601String(),
        ],
    ]);
    final id = _writeRecord(
      bookId: bookId,
      roundId: t.roundId,
      date: base,
      start: start,
      end: end,
      seconds: seconds,
      note: note,
      finished: finished,
      spans: encoded,
    );
    discardTimer();
    return id;
  });
}
