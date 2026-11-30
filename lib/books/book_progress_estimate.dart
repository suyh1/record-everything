import 'dart:convert';

import 'book_store.dart';

typedef BookEstimateRow = ({
  int recordId,
  DateTime date,
  int seconds,
  double start,
  double end,
});

class BookEstimatePreview {
  BookEstimatePreview._(
    this.bookId,
    this.roundId,
    this.finalPosition,
    this._snapshot,
    List<BookEstimateRow> rows,
    List<String> warnings,
  ) : rows = List.unmodifiable(rows),
      warnings = List.unmodifiable(warnings);
  final int bookId;
  final int roundId;
  final double? finalPosition;
  final String _snapshot;
  final List<BookEstimateRow> rows;
  final List<String> warnings;
}

class BookProgressEstimator {
  const BookProgressEstimator(this.store);
  final BookStore store;

  void _checkRound(int bookId, int roundId) {
    if (store.db.select('SELECT 1 FROM book_round WHERE id=? AND book_id=?', [
      roundId,
      bookId,
    ]).isEmpty) {
      throw StateError('这遍阅读记录已不存在。');
    }
  }

  BookEstimatePreview preview(
    int bookId, {
    required int roundId,
    double? finalPosition,
  }) {
    _checkRound(bookId, roundId);
    final book = store.book(bookId, includeCover: false);
    final low = book.firstPosition;
    final maximum = book.lastPosition;
    if (finalPosition != null &&
        (!finalPosition.isFinite ||
            finalPosition < low ||
            (maximum != null && finalPosition > maximum) ||
            (book.unit != BookUnit.percent &&
                finalPosition != finalPosition.roundToDouble()))) {
      throw FormatException('尾位置超出当前书籍的${book.unit.label}范围，或单位精度不符。');
    }

    final history = store.records(roundId: roundId).reversed.toList();
    // Include the inputs and their identities, even if two revisions would round to the same result.
    final snapshot = jsonEncode([
      book.unit.name,
      low,
      maximum,
      for (final row in history)
        [
          row.id,
          row.date.microsecondsSinceEpoch,
          row.start,
          row.end,
          row.seconds,
          row.finished,
          row.estimated,
          row.note,
        ],
    ]);
    final rows = <BookEstimateRow>[];
    final warnings = <String>[];
    final gap = <ReadingRecord>[];
    final ambiguousTimes = <int>{};
    final seenTimes = <int>{};
    for (final row in history) {
      if (row.seconds == 0 && row.start == null) continue;
      final stamp = row.date.microsecondsSinceEpoch;
      if (!seenTimes.add(stamp)) ambiguousTimes.add(stamp);
    }
    final noTime = history
        .where((r) => r.start == null && r.seconds == 0)
        .length;
    if (noTime > 0) warnings.add('$noTime 条打卡没有有效时长，保留原样。');

    var left = low;
    ReadingRecord? leftAnchor;
    void distribute(double? right, {ReadingRecord? rightAnchor}) {
      final missing = gap
          .where((r) => r.start == null && r.seconds > 0)
          .toList();
      if (missing.isEmpty) return;
      final firstDay = missing.first.date.toLocal();
      final context =
          '${firstDay.year}年${firstDay.month}月${firstDay.day}日起的 ${missing.length} 条打卡';
      if (gap.any((r) => r.estimated)) {
        warnings.add('$context 所在区间有旧估算。可先撤销本遍估算，再重新预览。');
        return;
      }
      if (ambiguousTimes.contains(leftAnchor?.date.microsecondsSinceEpoch) ||
          ambiguousTimes.contains(rightAnchor?.date.microsecondsSinceEpoch) ||
          missing.any(
            (r) => ambiguousTimes.contains(r.date.microsecondsSinceEpoch),
          )) {
        warnings.add('$context 中有同时发生的记录，顺序不明确，未补全。');
        return;
      }
      if (right == null) {
        warnings.add('$context 缺少结束位置。填写本遍尾位置后可补全。');
        return;
      }
      if (left < low ||
          (maximum != null && right > maximum) ||
          !left.isFinite ||
          !right.isFinite) {
        warnings.add('$context 的已知位置超出书籍范围，未补全。');
        return;
      }
      if (right <= left) {
        warnings.add('$context 的前后位置重叠或倒退，无法推断跳读或重读区间。');
        return;
      }
      final seconds = missing.fold(0.0, (sum, r) => sum + r.seconds);
      var elapsed = 0.0;
      var cursor = left;
      var tooSmall = 0;
      for (final r in missing) {
        elapsed += r.seconds;
        final raw = left + (right - left) * (elapsed / seconds);
        final rounded = book.unit == BookUnit.percent
            ? (raw * 100).roundToDouble() / 100
            : raw.roundToDouble();
        final next = elapsed == seconds
            ? right
            : rounded.clamp(cursor, right).toDouble();
        if (next > cursor) {
          rows.add((
            recordId: r.id,
            date: r.date,
            seconds: r.seconds,
            start: cursor,
            end: next,
          ));
        } else {
          tooSmall++;
        }
        cursor = next;
      }
      if (tooSmall > 0) {
        warnings.add('$context 中有 $tooSmall 条不足一个可分配的进度单位，保留原样。');
      }
    }

    for (final row in history) {
      // Only an explicitly recorded interval supplies an anchor. Previous estimates never do.
      if (row.start != null && row.end != null && !row.estimated) {
        distribute(row.start, rightAnchor: row);
        gap.clear();
        left = row.end!;
        leftAnchor = row;
      } else {
        gap.add(row);
      }
    }
    distribute(finalPosition);
    if (rows.isEmpty && warnings.isEmpty) warnings.add('本遍没有需要补全的打卡。');
    return BookEstimatePreview._(
      bookId,
      roundId,
      finalPosition,
      snapshot,
      rows,
      warnings,
    );
  }

  int apply(BookEstimatePreview plan) => store.transaction(() {
    late final BookEstimatePreview current;
    try {
      current = preview(
        plan.bookId,
        roundId: plan.roundId,
        finalPosition: plan.finalPosition,
      );
    } on FormatException {
      throw StateError('书籍的进度单位或范围已变化，请重新预览。');
    }
    if (current._snapshot != plan._snapshot) {
      throw StateError('打卡或书籍范围已变化，请重新预览后再应用。');
    }
    for (final row in current.rows) {
      // Leave dates, spans, seconds, notes, and explicit completion events untouched.
      store.db.execute(
        '''UPDATE book_record SET start_pos=?,end_pos=?,start_fraction=NULL,end_fraction=NULL,estimated=1
        WHERE round_id=? AND id=? AND start_pos IS NULL AND end_pos IS NULL AND estimated=0''',
        [row.start, row.end, plan.roundId, row.recordId],
      );
      if (store.db.updatedRows != 1) throw StateError('记录已变化，请重新预览。');
    }
    return current.rows.length;
  });

  int undo(int bookId, {required int roundId}) => store.transaction(() {
    _checkRound(bookId, roundId);
    store.db.execute(
      '''UPDATE book_record SET start_pos=NULL,end_pos=NULL,start_fraction=NULL,end_fraction=NULL,estimated=0
      WHERE round_id=? AND estimated=1''',
      [roundId],
    );
    return store.db.updatedRows;
  });
}
