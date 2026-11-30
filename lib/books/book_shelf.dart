import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import '../library.dart';
import 'book_catalog.dart';
import 'book_detail.dart';
import 'book_editor.dart';
import 'book_notes.dart';
import 'book_organizer.dart';
import 'book_stats.dart';
import 'book_store.dart';
import 'book_transfer.dart';

class BookShelf extends StatefulWidget {
  const BookShelf({
    super.key,
    required this.store,
    this.searchFocus,
    required this.mobile,
    required this.revision,
    required this.onChange,
  });
  final BookStore store;
  final FocusNode? searchFocus;
  final bool mobile;
  final int revision;
  final VoidCallback onChange;

  @override
  State<BookShelf> createState() => _BookShelfState();
}

enum _Order {
  recent('最近阅读'),
  newest('最近入库'),
  finished('最近读完'),
  notes('笔记最多'),
  title('书名'),
  author('作者');

  const _Order(this.label);
  final String label;
}

class _BookShelfState extends State<BookShelf> {
  late final catalog = BookCatalog(widget.store);
  late List<Book> books;
  final progress = <int, ReadingProgress>{};
  late Map<int, DateTime> lastRead;
  late Map<int, DateTime> lastFinished;
  late Map<int, int> noteCounts;
  final search = TextEditingController();
  final filters = <BookFacet, String>{};
  BookStatus? status;
  _Order order = _Order.recent;
  bool reverseOrder = false;
  bool grid = true;
  int? pickedBook;

  void read() {
    books = widget.store.books(includeCovers: false);
    progress.clear();
    lastRead = catalog.lastReadDates();
    lastFinished = widget.store.lastFinishedDates();
    noteCounts = catalog.noteCounts();
    for (final facet in BookFacet.values) {
      if (filters.containsKey(facet) &&
          !catalog.names(facet, books).contains(filters[facet])) {
        filters.remove(facet);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    grid = catalog.coverView(mobile: widget.mobile) ?? !widget.mobile;
    read();
  }

  @override
  void didUpdateWidget(BookShelf old) {
    super.didUpdateWidget(old);
    if (widget.revision != old.revision) read();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  ReadingProgress progressFor(Book b) =>
      progress.putIfAbsent(b.id, () => widget.store.progress(b.id));

  List<Book> visible() {
    final words = search.text
        .toLowerCase()
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty);
    final result = books.where((b) {
      if (status != null && b.status != status) return false;
      if (filters.entries.any(
        (filter) => !filter.key.valuesFor(b).contains(filter.value),
      )) {
        return false;
      }
      final text = [
        b.title,
        b.author,
        b.isbn,
        b.publisher,
        b.series,
        b.note,
        b.source,
        b.shelf,
        b.category,
        ...b.tags,
      ].join(' ').toLowerCase();
      return words.every(text.contains);
    }).toList();
    result.sort((a, b) {
      final comparison = switch (order) {
        _Order.newest => (b.createdAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.createdAt?.millisecondsSinceEpoch ?? 0,
        ),
        _Order.notes => (noteCounts[b.id] ?? 0).compareTo(
          noteCounts[a.id] ?? 0,
        ),
        _Order.finished =>
          (lastFinished[b.id]?.millisecondsSinceEpoch ?? 0).compareTo(
            lastFinished[a.id]?.millisecondsSinceEpoch ?? 0,
          ),
        _Order.recent =>
          (lastRead[b.id]?.millisecondsSinceEpoch ?? 0).compareTo(
            lastRead[a.id]?.millisecondsSinceEpoch ?? 0,
          ),
        _Order.title => a.title.compareTo(b.title),
        _Order.author => a.author.compareTo(b.author),
      };
      final value = comparison != 0 ? comparison : b.id.compareTo(a.id);
      return reverseOrder ? -value : value;
    });
    return result;
  }

  Future<void> open(Future<void> Function() action) async {
    await action();
    if (mounted) widget.onChange();
  }

  Future<void> detail(int id) =>
      open(() => showBookDetail(context, widget.store, id));

  Future<void> addBook() => open(() async {
    final id = await showBookEditor(context, widget.store);
    if (id != null && mounted) await showBookDetail(context, widget.store, id);
  });

  Future<void> start(Book b) async {
    try {
      final timer = widget.store.activeTimer;
      if (timer == null) {
        widget.store.startTimer(b.id);
      } else if (timer.bookId == b.id && !timer.running) {
        widget.store.resumeTimer();
      }
      await detail(timer?.bookId ?? b.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('计时未能启动：$e')));
      }
    }
  }

  Future<void> chooseFilters() async {
    final options = {
      for (final group in BookFacet.values) group: catalog.names(group, books),
    };
    final draft = {...filters};
    var sort = order;
    var reversed = reverseOrder;
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('筛选与排序'),
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<_Order>(
                  initialValue: sort,
                  decoration: const InputDecoration(labelText: '排序'),
                  isExpanded: true,
                  items: [
                    for (final value in _Order.values)
                      DropdownMenuItem(value: value, child: Text(value.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) sort = v;
                  },
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('反向排列'),
                  value: reversed,
                  onChanged: (value) => refresh(() => reversed = value),
                ),
                for (final group in BookFacet.values)
                  if (options[group]!.isNotEmpty)
                    DropdownButtonFormField<String>(
                      key: ValueKey('${group.name}-${draft[group]}'),
                      initialValue: draft[group] ?? '',
                      isExpanded: true,
                      decoration: InputDecoration(labelText: group.label),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('全部')),
                        for (final name in options[group]!)
                          DropdownMenuItem(
                            value: name,
                            child: Text(name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => refresh(() {
                        if (v == null || v.isEmpty) {
                          draft.remove(group);
                        } else {
                          draft[group] = v;
                        }
                      }),
                    ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => refresh(draft.clear),
              child: const Text('清除筛选'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('应用'),
            ),
          ],
        ),
      ),
    );
    if (apply == true && mounted) {
      setState(() {
        filters
          ..clear()
          ..addAll(draft);
        order = sort;
        reverseOrder = reversed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = visible();
    final timer = widget.store.activeTimer;
    final inProgress =
        books.where((b) => b.status == BookStatus.reading).toList()..sort(
          (a, b) => (lastRead[b.id]?.millisecondsSinceEpoch ?? b.id).compareTo(
            lastRead[a.id]?.millisecondsSinceEpoch ?? a.id,
          ),
        );
    final continuing = timer == null
        ? inProgress.where((book) => book.id == pickedBook).firstOrNull ??
              inProgress.firstOrNull
        : books.where((b) => b.id == timer.bookId).firstOrNull;
    return LayoutBuilder(
      builder: (context, box) {
        final margin = widget.mobile
            ? 18.0
            : (box.maxWidth > 820 ? 40.0 : 22.0);
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final minTileWidth = widget.mobile ? 148.0 : 230.0;
        final columns = grid
            ? ((box.maxWidth - 2 * margin + 12) /
                      (minTileWidth * scale.clamp(1.0, 2.0)))
                  .floor()
                  .clamp(1, 4)
            : 1;
        final actions = [
          (
            Icons.bar_chart_rounded,
            '阅读统计',
            () => open(() => showBookStats(context, widget.store)),
          ),
          (
            Icons.format_quote_rounded,
            '阅读笔记',
            () => open(() => showBookNotes(context, widget.store)),
          ),
          (
            Icons.folder_open_outlined,
            '整理书库',
            () => open(
              () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => BookOrganizer(store: widget.store),
                ),
              ),
            ),
          ),
          (
            Icons.import_export_rounded,
            '导入导出',
            () => open(() => showBookTransfer(context, widget.store)),
          ),
        ];
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1250),
            child: CustomScrollView(
              key: const PageStorageKey('reading-shelf'),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    widget.mobile ? 18 : 28,
                    margin,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '阅读书架',
                          style: TextStyle(
                            fontSize: widget.mobile ? 34 : 42,
                            height: 1.22,
                            fontWeight: FontWeight.w700,
                            color: archiveInk,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final (icon, label, callback) in actions)
                              TextButton.icon(
                                onPressed: callback,
                                icon: Icon(icon, size: 18),
                                label: Text(label),
                                style: TextButton.styleFrom(
                                  foregroundColor: archiveInk,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (continuing != null) ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '正在读 · ${inProgress.length} 本',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                              if (inProgress.length > 1 && timer == null) ...[
                                IconButton(
                                  tooltip: '上一本在读书籍',
                                  icon: const Icon(Icons.chevron_left),
                                  onPressed: () => setState(
                                    () => pickedBook =
                                        inProgress[(inProgress.indexOf(
                                                      continuing,
                                                    ) -
                                                    1) %
                                                inProgress.length]
                                            .id,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '下一本在读书籍',
                                  icon: const Icon(Icons.chevron_right),
                                  onPressed: () => setState(
                                    () => pickedBook =
                                        inProgress[(inProgress.indexOf(
                                                      continuing,
                                                    ) +
                                                    1) %
                                                inProgress.length]
                                            .id,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          _ReadingCard(
                            book: continuing,
                            progress: progressFor(continuing),
                            timer: timer,
                            wide: !widget.mobile && box.maxWidth / scale >= 700,
                            lastRead: lastRead[continuing.id],
                            onOpen: () => detail(continuing.id),
                            onStart: () => start(continuing),
                            onCheckIn: () => open(
                              () => showBookDetail(
                                context,
                                widget.store,
                                continuing.id,
                                checkIn: true,
                              ),
                            ),
                          ),
                        ] else if (books.isEmpty)
                          _Welcome(
                            onAdd: addBook,
                            onImport: () => open(
                              () => showBookTransfer(context, widget.store),
                            ),
                          ),
                        if (books.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: search,
                                  focusNode: widget.searchFocus,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    labelText: '搜索书架',
                                    hintText: '书名、作者、ISBN 或标签',
                                    prefixIcon: const Icon(Icons.search),
                                    suffixIcon: search.text.isEmpty
                                        ? null
                                        : IconButton(
                                            tooltip: '清除搜索',
                                            icon: const Icon(Icons.close),
                                            onPressed: () {
                                              search.clear();
                                              setState(() {});
                                            },
                                          ),
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                onPressed: chooseFilters,
                                tooltip: '筛选与排序',
                                icon: Icon(
                                  Icons.tune,
                                  color: filters.isEmpty
                                      ? archiveInk
                                      : archiveAccent,
                                ),
                              ),
                              IconButton(
                                key: ValueKey(grid ? 'view-list' : 'view-grid'),
                                tooltip: grid ? '列表视图' : '封面视图',
                                onPressed: () => setState(() {
                                  grid = !grid;
                                  catalog.saveCoverView(
                                    mobile: widget.mobile,
                                    grid: grid,
                                  );
                                }),
                                icon: Icon(
                                  grid
                                      ? Icons.view_list_outlined
                                      : Icons.grid_view,
                                ),
                              ),
                            ],
                          ),
                          if (filters.isNotEmpty)
                            Wrap(
                              spacing: 6,
                              children: [
                                for (final f in filters.entries)
                                  InputChip(
                                    label: Text('${f.key.label} · ${f.value}'),
                                    onDeleted: () =>
                                        setState(() => filters.remove(f.key)),
                                  ),
                              ],
                            ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final s in <BookStatus?>[
                                  null,
                                  ...BookStatus.values,
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      showCheckmark: false,
                                      label: Text(s?.label ?? '全部状态'),
                                      selected: status == s,
                                      onSelected: (_) =>
                                          setState(() => status = s),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            '${results.length} 本书 · ${order.label}${reverseOrder ? '（反向）' : ''}',
                            style: const TextStyle(
                              color: archiveMuted,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (results.isEmpty)
                            TextButton(
                              onPressed: () {
                                search.clear();
                                setState(() {
                                  filters.clear();
                                  status = null;
                                });
                              },
                              child: const Text('没有匹配的书籍，清除筛选'),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  sliver: SliverList.builder(
                    itemCount: (results.length / columns).ceil(),
                    itemBuilder: (_, row) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var col = 0; col < columns; col++) ...[
                              if (col > 0) const SizedBox(width: 12),
                              Expanded(
                                child: row * columns + col >= results.length
                                    ? const SizedBox()
                                    : Builder(
                                        builder: (_) {
                                          final b =
                                              results[row * columns + col];
                                          return _BookTile(
                                            book: b,
                                            progress: progressFor(b),
                                            onOpen: () => detail(b.id),
                                            tiled: columns > 1,
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: widget.mobile
                        ? MediaQuery.paddingOf(context).bottom + 28
                        : 28,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _position(Book b, ReadingProgress p) {
  final x = p.current;
  final value = x == x.roundToDouble()
      ? x.toStringAsFixed(0)
      : x.toStringAsFixed(1);
  if (p.count == 0 && x <= b.startPage && b.status != BookStatus.finished) {
    return '尚未打卡';
  }
  return switch (b.unit) {
    BookUnit.pages => '第 $value 页',
    BookUnit.percent => '读到 $value%',
    BookUnit.location => '位置 $value',
  };
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.book, {this.width = 48, this.height = 66});
  final Book book;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: width,
        height: height,
        child: MediaArtwork(
          medium: Medium.book,
          workId: book.id,
          cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
        ),
      ),
    );
  }
}

class _ReadingCard extends StatelessWidget {
  const _ReadingCard({
    required this.book,
    required this.progress,
    required this.timer,
    required this.wide,
    required this.lastRead,
    required this.onOpen,
    required this.onStart,
    required this.onCheckIn,
  });
  final Book book;
  final ReadingProgress progress;
  final ReadingTimer? timer;
  final bool wide;
  final DateTime? lastRead;
  final VoidCallback onOpen, onStart, onCheckIn;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: archiveInk,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(
      padding: EdgeInsets.all(wide ? 24 : 18),
      child: Row(
        children: [
          _Thumbnail(book, width: wide ? 85 : 62, height: wide ? 118 : 85),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  timer == null ? '继续阅读' : (timer!.running ? '阅读计时中' : '计时已暂停'),
                  style: const TextStyle(
                    color: Color(0xffe3c7af),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                TextButton(
                  onPressed: onOpen,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  [
                    if (book.author.isNotEmpty) book.author,
                    _position(book, progress),
                    if (!wide &&
                        progress.fraction != null &&
                        progress.count > 0)
                      '已读 ${(progress.fraction! * 100).round()}%',
                  ].join(' · '),
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: onStart,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: archiveInk,
                      ),
                      icon: Icon(
                        timer?.running == true
                            ? Icons.timer_outlined
                            : Icons.play_arrow,
                        size: 18,
                      ),
                      label: Text(
                        timer == null
                            ? '开始计时'
                            : timer!.running
                            ? '查看计时'
                            : '恢复计时',
                      ),
                    ),
                    TextButton(
                      onPressed: onCheckIn,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('补记阅读'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (wide) ...[
            const SizedBox(width: 22),
            SizedBox(
              width: 220,
              child: _CurrentRoundSummary(
                book: book,
                progress: progress,
                lastRead: lastRead,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _CurrentRoundSummary extends StatelessWidget {
  const _CurrentRoundSummary({
    required this.book,
    required this.progress,
    required this.lastRead,
  });
  final Book book;
  final ReadingProgress progress;
  final DateTime? lastRead;

  @override
  Widget build(BuildContext context) {
    final fraction = progress.fraction;
    final minutes = progress.seconds ~/ 60;
    final duration = minutes >= 60
        ? '${minutes ~/ 60} 小时 ${minutes % 60} 分'
        : '$minutes 分钟';
    final day = lastRead;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          fraction == null
              ? '本遍打卡 ${progress.count} 次'
              : '本遍已读 ${(fraction * 100).round()}%',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 17,
          ),
        ),
        if (fraction != null) ...[
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final start = book.firstPosition;
                final length = book.lastPosition! - start;
                return ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(
                    width: double.infinity,
                    height: 5,
                    child: Stack(
                      children: [
                        const Positioned.fill(
                          child: ColoredBox(color: Color(0xff494a4e)),
                        ),
                        for (final range in progress.ranges)
                          Positioned(
                            left:
                                (range.start - start) /
                                length *
                                constraints.maxWidth,
                            width:
                                (range.end - range.start) /
                                length *
                                constraints.maxWidth,
                            top: 0,
                            bottom: 0,
                            child: const ColoredBox(color: Color(0xffeca889)),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text('本遍累计 $duration', style: const TextStyle(color: Colors.white70)),
        if (day != null)
          Text(
            '最近打卡 ${day.year}/${day.month}/${day.day}',
            style: const TextStyle(color: Colors.white70),
          ),
      ],
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onAdd, required this.onImport});
  final VoidCallback onAdd, onImport;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: archiveSurface,
      border: Border.all(color: archiveLine),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        const SizedBox(
          width: 72,
          height: 98,
          child: ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(5)),
            child: MediaArtwork(medium: Medium.book),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '从第一本书开始',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 21),
              ),
              const SizedBox(height: 4),
              const Text(
                '记下读到的位置，再回来时接着读。',
                style: TextStyle(color: archiveMuted),
              ),
              const SizedBox(height: 8),
              Wrap(
                children: [
                  FilledButton(onPressed: onAdd, child: const Text('添加书籍')),
                  TextButton(onPressed: onImport, child: const Text('导入书单')),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _BookTile extends StatelessWidget {
  const _BookTile({
    required this.book,
    required this.progress,
    required this.onOpen,
    required this.tiled,
  });
  final Book book;
  final ReadingProgress progress;
  final VoidCallback onOpen;
  final bool tiled;
  @override
  Widget build(BuildContext context) {
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          book.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: archiveInk,
          ),
        ),
        if (book.author.isNotEmpty)
          Text(
            book.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: archiveMuted, fontSize: 13),
          ),
        const SizedBox(height: 3),
        Text(
          '${book.status.label} · ${_position(book, progress)}',
          style: const TextStyle(color: archiveMuted, fontSize: 13),
        ),
        if (progress.fraction != null && progress.count > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              value: progress.fraction!.clamp(0, 1),
              minHeight: 3,
              color: archiveAccent,
              backgroundColor: archiveLine,
            ),
          ),
      ],
    );
    return Material(
      color: tiled ? archiveSurface : Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tiled ? 9 : 0),
        side: BorderSide(color: tiled ? archiveLine : Colors.transparent),
      ),
      child: InkWell(
        onTap: onOpen,
        child: tiled
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Ink(
                    color: const Color(0xffefede8),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: _Thumbnail(book, width: 79, height: 106),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.all(12), child: details),
                ],
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    _Thumbnail(book),
                    const SizedBox(width: 12),
                    Expanded(child: details),
                  ],
                ),
              ),
      ),
    );
  }
}
