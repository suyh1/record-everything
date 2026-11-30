import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../archive_style.dart';
import '../library.dart';
import 'book_editor.dart';
import 'book_notes.dart';
import 'book_note_exchange.dart';
import 'book_note_store.dart' show BookNotes;
import 'book_overlay.dart';
import 'book_progress_estimate.dart';
import 'book_store.dart';

part 'book_detail_record.dart';
part 'book_detail_estimate.dart';
part 'book_detail_progress.dart';

Future<void> showBookDetail(
  BuildContext context,
  BookStore store,
  int bookId, {
  bool checkIn = false,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    settings: RouteSettings(name: '/books/$bookId'),
    builder: (_) => _BookDetail(store: store, bookId: bookId, checkIn: checkIn),
  ),
);

bool _touch(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.iOS ||
  TargetPlatform.android ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

String _num(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
String _unit(Book book) => switch (book.unit) {
  BookUnit.pages => '页',
  BookUnit.percent => '%',
  BookUnit.location => '位置',
};
String _position(Book book, num value) => switch (book.unit) {
  BookUnit.pages => '第 ${_num(value)} 页',
  BookUnit.percent => '${_num(value)}%',
  BookUnit.location => '位置 ${_num(value)}',
};
String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _time(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String _duration(int seconds) {
  if (seconds < 60) return '$seconds 秒';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes 分钟';
  return '${minutes ~/ 60} 小时${minutes % 60 == 0 ? '' : ' ${minutes % 60} 分钟'}';
}

String _error(Object error) => switch (error) {
  FormatException(:final message) => message,
  StateError(:final message) => message,
  ArgumentError(:final message) => message?.toString() ?? '请检查填写的内容。',
  SqliteException() => '写入失败，请检查可用空间后重试。',
  _ => '无法保存更改，请重试。',
};

Future<bool> _confirm(
  BuildContext context,
  String title,
  String details,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(details),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class _BookDetail extends StatefulWidget {
  const _BookDetail({
    required this.store,
    required this.bookId,
    required this.checkIn,
  });
  final bool checkIn;
  final BookStore store;
  final int bookId;
  @override
  State<_BookDetail> createState() => _BookDetailState();
}

class _BookDetailState extends State<_BookDetail> {
  BookStore get store => widget.store;
  int get id => widget.bookId;
  int? selectedRound;
  bool deleted = false;

  @override
  void initState() {
    super.initState();
    if (widget.checkIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) record(store.book(id), store.rounds(id).first);
      });
    }
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  bool write(void Function() change) {
    try {
      change();
      refresh();
      return true;
    } on Object catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_error(e))));
      return false;
    }
  }

  Future<void> record(
    Book book,
    ReadingRound round, {
    ReadingRecord? existing,
    ReadingTimer? timer,
    bool finish = false,
  }) async {
    // Freeze the counter while its final progress is being entered.
    if (timer?.running == true && !write(store.pauseTimer)) return;
    final active = timer == null ? null : store.activeTimer;
    final saved = await _showRecordForm(
      context,
      store,
      book,
      round,
      existing,
      active,
      finish: finish,
    );
    if (!mounted) return;
    if (saved != true &&
        timer?.running == true &&
        store.activeTimer?.bookId == id) {
      write(store.resumeTimer);
    } else {
      refresh();
    }
  }

  Future<void> editMetadata() async {
    await showBookEditor(context, store, bookId: id);
    refresh();
  }

  Future<void> notes(BookNoteKind kind) async {
    await showBookNotes(context, store, bookId: id, initialKind: kind);
    refresh();
  }

  Future<void> deleteBook(Book book) async {
    if (await _confirm(
          context,
          '删除《${book.title}》？',
          '本书的阅读记录、计时、书摘和书评将一起删除。',
          '删除书籍',
        ) &&
        mounted) {
      try {
        store.deleteBook(id);
        deleted = true;
        Navigator.of(context).pop();
      } on Object catch (e) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error(e))));
      }
    }
  }

  Future<void> estimate(
    Book book,
    ReadingRound round, {
    bool undo = false,
  }) async {
    try {
      final message = undo
          ? await _undoEstimates(context, store, book, round)
          : await _showEstimate(context, store, book, round);
      if (!mounted) return;
      refresh();
      if (message != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error(error))));
      }
    }
  }

  Future<void> deleteRecord(ReadingRecord item) async {
    if (await _confirm(context, '删除这次阅读记录？', '删除后会重新计算本遍进度、时长和读完日期。', '删除记录') &&
        mounted) {
      write(() => store.deleteRecord(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (deleted) return const SizedBox.shrink();
    // Re-read the persisted session and book when another detail route closes.
    ModalRoute.isCurrentOf(context);
    final Book book;
    try {
      book = store.book(id);
    } on StateError {
      return Scaffold(
        appBar: AppBar(title: const Text('书籍详情')),
        body: const Center(child: Text('这本书已从馆藏移除。')),
      );
    }
    final rounds = store.rounds(id);
    final current = rounds.first;
    final round =
        rounds.where((r) => r.id == selectedRound).firstOrNull ?? current;
    final records = store.records(bookId: id, roundId: round.id);
    final progress = store.progress(id, roundId: round.id);
    final timer = store.activeTimer;
    final mobile = _touch(context);
    final counts = BookNotes(store.db).counts(id);
    final events =
        <({DateTime date, ReadingRecord? item, String label})>[
          for (final item in records)
            (
              date: item.date,
              item: item,
              label: item.finished ? '打卡读完' : '阅读打卡',
            ),
          if (round.markedOnly && round.finishedAt != null)
            (date: round.finishedAt!, item: null, label: '标记读完'),
          if (round.number == 1 && book.createdAt != null)
            (date: book.createdAt!, item: null, label: '加入书架'),
        ]..sort((a, b) {
          final dateOrder = b.date.compareTo(a.date);
          return dateOrder != 0
              ? dateOrder
              : (b.item?.id ?? -1).compareTo(a.item?.id ?? -1);
        });

    final section = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: rounds.length > 1
                  ? DropdownButton<int>(
                      value: round.id,
                      isExpanded: true,
                      items: [
                        for (final r in rounds)
                          DropdownMenuItem(
                            value: r.id,
                            child: Text(
                              '第 ${r.number} 遍${r.finishedAt == null ? '' : ' · 已读完'}',
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => selectedRound = value),
                    )
                  : Text(
                      '第 ${round.number} 遍阅读',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: archiveMuted,
                      ),
                    ),
            ),
            roundMenu(
              book,
              round,
              rounds,
              records,
              allowRoundChanges: timer?.bookId != id,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ProgressSummary(
          book: book,
          round: round,
          data: progress,
          records: records,
          excerptCount: counts[BookNoteKind.excerpt] ?? 0,
        ),
        const SizedBox(height: 20),
        buildActions(book, round, current, timer),
        const SizedBox(height: 28),
        const Divider(height: 1, color: archiveLine),
        const SizedBox(height: 18),
        Text(
          '阅读历程',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        if (records.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              round.finishedAt == null
                  ? '本遍还没有阅读记录。'
                  : '读完于 ${_date(round.finishedAt!)}，没有打卡记录。',
            ),
          ),
      ],
    );
    final profile = _Profile(book: book, mobile: mobile, onNotes: notes);
    Widget list({required bool includeProfile, required EdgeInsets padding}) =>
        CustomScrollView(
          key: PageStorageKey('book-reading-$id'),
          slivers: [
            SliverPadding(
              padding: padding,
              sliver: SliverList.list(
                children: [
                  if (includeProfile) ...[
                    profile,
                    const SizedBox(height: 24),
                    const Divider(height: 1, color: archiveLine),
                    const SizedBox(height: 20),
                  ],
                  section,
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(padding.left, 0, padding.right, 24),
              sliver: SliverList.builder(
                itemCount: events.length,
                itemBuilder: (_, i) {
                  final event = events[i], item = event.item;
                  final firstDay =
                      i == 0 ||
                      !DateUtils.isSameDay(event.date, events[i - 1].date);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (firstDay)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
                          child: Text(
                            _date(event.date),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      Stack(
                        children: [
                          const Positioned(
                            left: 6,
                            top: 0,
                            bottom: 0,
                            width: 1,
                            child: ColoredBox(color: archiveLine),
                          ),
                          Positioned(
                            left: 3,
                            top: 21,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: item?.finished == true
                                    ? archiveAccent
                                    : archiveMuted,
                              ),
                              child: const SizedBox.square(dimension: 7),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 20),
                            child: item == null
                                ? ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(event.label),
                                    subtitle: Text(_time(event.date)),
                                  )
                                : _RecordRow(
                                    book: book,
                                    item: item,
                                    edit: () =>
                                        record(book, round, existing: item),
                                    delete: () => deleteRecord(item),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
    return Scaffold(
      appBar: AppBar(
        title: const Text('书籍详情'),
        backgroundColor: archivePaper,
        actions: [
          IconButton(
            tooltip: '编辑书籍',
            onPressed: editMetadata,
            icon: const Icon(Icons.edit_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: '书籍选项',
            onSelected: (action) async {
              final notesStore = BookNotes(store.db);
              switch (action) {
                case 'estimate':
                  await estimate(book, round);
                case 'import':
                  await showNoteImport(
                    context,
                    notesStore,
                    bookId: id,
                    books: store,
                  );
                  refresh();
                case 'export':
                  await showNoteExport(
                    context,
                    notesStore,
                    notesStore.list(bookId: id),
                    bookId: id,
                  );
                case 'delete':
                  await deleteBook(book);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'estimate', child: Text('自动补全进度')),
              const PopupMenuItem(value: 'import', child: Text('导入书摘')),
              const PopupMenuItem(value: 'export', child: Text('导出笔记')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'delete', child: Text('删除书籍')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: LayoutBuilder(
              builder: (context, box) {
                if (!mobile && box.maxWidth >= 780) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: math.min(340, box.maxWidth * .34),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(28, 24, 24, 32),
                          child: profile,
                        ),
                      ),
                      const VerticalDivider(width: 1, color: archiveLine),
                      Expanded(
                        child: list(
                          includeProfile: false,
                          padding: const EdgeInsets.fromLTRB(32, 24, 28, 0),
                        ),
                      ),
                    ],
                  );
                }
                return list(
                  includeProfile: true,
                  padding: EdgeInsets.fromLTRB(
                    mobile ? 20 : 32,
                    16,
                    mobile ? 20 : 32,
                    0,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget roundMenu(
    Book book,
    ReadingRound round,
    List<ReadingRound> rounds,
    List<ReadingRecord> records, {
    required bool allowRoundChanges,
  }) {
    final latest = round.id == rounds.first.id;
    final previous = rounds.elementAtOrNull(rounds.indexOf(round) + 1);
    final canMerge =
        previous != null &&
        round.finishedAt != null &&
        !round.markedOnly &&
        previous.finishedAt != null &&
        !previous.markedOnly;
    final hasEstimate = records.any((r) => r.estimated);
    final actions = <PopupMenuEntry<String>>[
      if (hasEstimate ||
          records.any((r) => r.seconds > 0 && r.start == null && r.end == null))
        const PopupMenuItem(value: 'estimate', child: Text('自动补全进度')),
      if (hasEstimate)
        const PopupMenuItem(value: 'undoEstimate', child: Text('撤销本遍估算')),
      if (allowRoundChanges) ...[
        if (round.finishedAt != null)
          const PopupMenuItem(value: 'date', child: Text('修改读完日期')),
        if (latest && round.finishedAt != null && !round.markedOnly)
          const PopupMenuItem(value: 'resume', child: Text('改回在读')),
        if (latest && round.revertedFinish != null)
          const PopupMenuItem(value: 'restore', child: Text('恢复已读')),
        if (latest &&
            round.number > 1 &&
            records.isEmpty &&
            round.finishedAt == null)
          const PopupMenuItem(value: 'undo', child: Text('撤销本次重读')),
        if (canMerge)
          const PopupMenuItem(value: 'merge', child: Text('与上一遍合并')),
      ],
    ];
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: '遍次选项',
      itemBuilder: (_) => actions,
      onSelected: (action) async {
        if (action == 'estimate' || action == 'undoEstimate') {
          await estimate(book, round, undo: action == 'undoEstimate');
          return;
        }
        if (action == 'date') {
          final before = round.finishedAt!;
          final today = DateTime.now();
          final day = await showDatePicker(
            context: context,
            initialDate: before,
            firstDate: DateTime(math.min(1, before.year)),
            lastDate: before.isAfter(today) ? before : today,
          );
          if (day != null && mounted) {
            write(
              () => store.setRoundFinishedDate(
                id,
                round.id,
                DateTime(
                  day.year,
                  day.month,
                  day.day,
                  before.hour,
                  before.minute,
                ),
              ),
            );
          }
          return;
        }
        final (title, message, confirm) = switch (action) {
          'resume' => ('改回正在读？', '本遍的阅读区间和时长会保留，完读标记将清除。', '改回在读'),
          'restore' => ('恢复已读？', '将恢复上次完读日期及其打卡标记。', '恢复已读'),
          'undo' => ('撤销本次重读？', '将返回上一遍阅读记录。', '撤销重读'),
          _ => ('与上一遍合并？', '这两遍的打卡将归入同一遍，保留阅读时长与区间。', '合并遍次'),
        };
        if (!await _confirm(context, title, message, confirm) || !mounted) {
          return;
        }
        write(() {
          switch (action) {
            case 'resume':
              store.setStatus(id, BookStatus.reading);
            case 'restore':
              store.setStatus(id, BookStatus.finished);
            case 'undo':
              store.undoReread(id);
            case 'merge':
              store.mergeRounds(id, previous!.id, round.id);
          }
          selectedRound = null;
        });
      },
    );
  }

  Widget buildActions(
    Book book,
    ReadingRound round,
    ReadingRound current,
    ReadingTimer? timer,
  ) {
    final latest = round.id == current.id;
    final finished =
        round.finishedAt != null ||
        (latest && book.status == BookStatus.finished);
    final own = timer?.bookId == id && timer?.roundId == round.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (own)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TimerReadout(timer: timer!),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (own) ...[
              FilledButton.icon(
                onPressed: () =>
                    write(timer.running ? store.pauseTimer : store.resumeTimer),
                icon: Icon(timer!.running ? Icons.pause : Icons.play_arrow),
                label: Text(timer.running ? '暂停计时' : '继续计时'),
              ),
              OutlinedButton(
                onPressed: () => record(book, round, timer: timer),
                child: const Text('结束计时'),
              ),
              TextButton(
                onPressed: () async {
                  if (await _confirm(
                        context,
                        '放弃这次计时？',
                        '此次计时不会计入阅读历程。',
                        '放弃计时',
                      ) &&
                      mounted) {
                    write(store.discardTimer);
                  }
                },
                child: const Text('放弃计时'),
              ),
            ] else if (latest && !finished && timer == null)
              FilledButton.icon(
                onPressed: () => write(() => store.startTimer(id)),
                icon: const Icon(Icons.play_arrow),
                label: const Text('开始计时'),
              )
            else if (latest && timer != null && timer.bookId != id)
              OutlinedButton.icon(
                onPressed: () async {
                  await showBookDetail(context, store, timer.bookId);
                  refresh();
                },
                icon: const Icon(Icons.timer_outlined),
                label: const Text('查看计时中的书'),
              ),
            if (latest && finished && !own)
              FilledButton.icon(
                onPressed: () => write(() {
                  store.reread(id);
                  selectedRound = null;
                }),
                icon: const Icon(Icons.replay),
                label: const Text('开始重读'),
              ),
            OutlinedButton.icon(
              onPressed: () => record(book, round),
              icon: const Icon(Icons.post_add),
              label: const Text('补录阅读'),
            ),
            if (latest && !finished && !own)
              TextButton(
                onPressed: () => record(book, round, finish: true),
                child: const Text('快速读完'),
              ),
            if (latest &&
                !kIsWeb &&
                Theme.of(context).platform == TargetPlatform.android)
              BookOverlayButton(bookId: id, title: book.title),
          ],
        ),
      ],
    );
  }
}

class _Profile extends StatelessWidget {
  const _Profile({
    required this.book,
    required this.mobile,
    required this.onNotes,
  });
  final Book book;
  final bool mobile;
  final ValueChanged<BookNoteKind> onNotes;
  @override
  Widget build(BuildContext context) {
    final cover = book.cover;
    final art = ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: AspectRatio(
        aspectRatio: .77,
        child: cover == null
            ? const MediaArtwork(medium: Medium.book)
            : Image.memory(
                cover,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const MediaArtwork(medium: Medium.book),
              ),
      ),
    );
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          book.status.label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: archiveAccent,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          book.title,
          style: TextStyle(
            fontSize: mobile ? 28 : 35,
            height: 1.22,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (book.author.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(book.author, style: const TextStyle(fontSize: 17)),
          ),
        if (book.series.isNotEmpty)
          Text(book.series, style: const TextStyle(color: archiveMuted)),
      ],
    );
    final metadata = [
      if (book.publisher.isNotEmpty) book.publisher,
      if (book.isbn.isNotEmpty) 'ISBN ${book.isbn}',
      if (book.category.isNotEmpty) book.category,
      if (book.shelf.isNotEmpty) '书架 · ${book.shelf}',
      if (book.source.isNotEmpty) '来源 · ${book.source}',
      if (book.wordCount != null) '${book.wordCount} 字',
      if (book.startPage > 0 && book.unit != BookUnit.percent)
        '本册起始${_position(book, book.startPage)}',
      ...book.tags.map((tag) => '#$tag'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mobile)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 80, child: art),
              const SizedBox(width: 16),
              Expanded(child: title),
            ],
          )
        else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(width: 125, child: art),
          ),
          const SizedBox(height: 16),
          title,
        ],
        if (metadata.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              metadata.join('  ·  '),
              style: const TextStyle(
                color: archiveMuted,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
        if (book.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(book.note),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (kind, icon, label) in [
              (BookNoteKind.excerpt, Icons.format_quote, '书摘'),
              (BookNoteKind.thought, Icons.chat_bubble_outline, '想法'),
              (BookNoteKind.review, Icons.rate_review_outlined, '书评'),
            ])
              TextButton.icon(
                onPressed: () => onNotes(kind),
                icon: Icon(icon, size: 18),
                label: Text(label),
              ),
          ],
        ),
      ],
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.book,
    required this.item,
    required this.edit,
    required this.delete,
  });
  final Book book;
  final ReadingRecord item;
  final VoidCallback edit, delete;
  @override
  Widget build(BuildContext context) {
    final info = [
      if (item.start != null && item.end != null)
        '${_num(item.start!)} → ${_num(item.end!)} ${_unit(book)}'
      else if (item.end != null)
        _position(book, item.end!),
      if (item.estimated) '估算区间',
      if (item.seconds > 0) _duration(item.seconds),
    ].join('  ·  ');
    return Column(
      children: [
        ListTile(
          key: ValueKey('reading-record-${item.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${_time(item.date)}   ${item.finished ? '打卡读完' : '阅读打卡'}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            [
              if (info.isNotEmpty) info,
              if (item.note.isNotEmpty) item.note,
            ].join('\n'),
          ),
          onTap: edit,
          trailing: PopupMenuButton<String>(
            tooltip: '记录选项',
            onSelected: (action) => action == 'edit' ? edit() : delete(),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('修改记录')),
              const PopupMenuItem(value: 'delete', child: Text('删除记录')),
            ],
          ),
        ),
        const Divider(height: 1, color: archiveLine),
      ],
    );
  }
}
