part of 'book_detail.dart';

Future<String?> _showEstimate(
  BuildContext context,
  BookStore store,
  Book book,
  ReadingRound round,
) {
  final page = _EstimatePage(store: store, book: book, round: round);
  if (_touch(context)) {
    return Navigator.push<String>(
      context,
      archiveRoute<String>(
        context,
        (_) => page,
        settings: RouteSettings(
          name: '/books/${book.id}/rounds/${round.number}/estimate',
        ),
      ),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: archivePaper,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 650),
        child: page,
      ),
    ),
  );
}

Future<String?> _undoEstimates(
  BuildContext context,
  BookStore store,
  Book book,
  ReadingRound round,
) async {
  final count = store
      .records(bookId: book.id, roundId: round.id)
      .where((r) => r.estimated)
      .length;
  if (count == 0) return '本遍没有可撤销的估算区间。';
  final confirmed = await _confirm(
    context,
    '撤销第 ${round.number} 遍的估算？',
    '将清除 $count 条估算区间，并保留原有时长、心得及手动修订的区间。',
    '确认撤销',
  );
  if (!confirmed) return null;
  final removed = BookProgressEstimator(store).undo(book.id, roundId: round.id);
  return '已撤销 $removed 条估算区间。';
}

class _EstimatePage extends StatefulWidget {
  const _EstimatePage({
    required this.store,
    required this.book,
    required this.round,
  });
  final BookStore store;
  final Book book;
  final ReadingRound round;
  @override
  State<_EstimatePage> createState() => _EstimatePageState();
}

class _EstimatePageState extends State<_EstimatePage> {
  final end = TextEditingController();
  late final estimator = BookProgressEstimator(widget.store);
  late final records = widget.store.records(
    bookId: widget.book.id,
    roundId: widget.round.id,
  );
  bool get hasMissing =>
      records.any((r) => r.start == null && r.end == null && r.seconds > 0);
  bool get hasEstimates => records.any((r) => r.estimated);
  BookEstimatePreview? plan;
  String? problem;
  bool closing = false;

  @override
  void dispose() {
    end.dispose();
    super.dispose();
  }

  void preview() {
    if (closing) return;
    FocusScope.of(context).unfocus();
    try {
      final input = end.text.trim();
      final value = input.isEmpty ? null : double.tryParse(input);
      if (input.isNotEmpty && (value == null || !value.isFinite)) {
        throw const FormatException('请填写有效的结束位置。');
      }
      final result = estimator.preview(
        widget.book.id,
        roundId: widget.round.id,
        finalPosition: value,
      );
      setState(() {
        plan = result;
        problem = null;
      });
    } on Object catch (e) {
      setState(() {
        plan = null;
        problem = _error(e);
      });
    }
  }

  void apply() {
    final selected = plan;
    if (closing || selected == null || selected.rows.isEmpty) return;
    try {
      final count = estimator.apply(selected);
      closing = true;
      Navigator.pop(context, '已补全 $count 条估算区间。');
    } on Object catch (e) {
      setState(() {
        plan = null;
        problem = _error(e);
      });
    }
  }

  Future<void> undo() async {
    if (closing) return;
    try {
      final message = await _undoEstimates(
        context,
        widget.store,
        widget.book,
        widget.round,
      );
      if (message != null && mounted) {
        closing = true;
        Navigator.pop(context, message);
      }
    } on Object catch (e) {
      if (mounted) setState(() => problem = _error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = _touch(context);
    final selected = plan;
    final rows = selected?.rows;
    final applies = rows != null && rows.isNotEmpty;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${widget.book.title} · 第 ${widget.round.number} 遍',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          hasMissing
              ? '缺少进度的记录将按阅读时长分摊。填写最近一次读到的位置，可补全末段记录。留空时，仅估算前后已有位置的区间。'
              : '本遍没有待补全的时长记录。',
          style: const TextStyle(color: archiveMuted, height: 1.5),
        ),
        if (hasMissing) ...[
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('estimate-final-position'),
            controller: end,
            decoration: InputDecoration(
              labelText: '最近一次结束位置（${_unit(widget.book)}）',
            ),
            keyboardType: TextInputType.numberWithOptions(
              decimal: widget.book.unit == BookUnit.percent,
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => preview(),
            onChanged: (_) {
              if (plan != null || problem != null) {
                setState(() {
                  plan = null;
                  problem = null;
                });
              }
            },
          ),
        ],
        if (hasEstimates)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: undo,
              icon: const Icon(Icons.undo_outlined, size: 18),
              label: const Text('撤销本遍估算'),
            ),
          ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        if (selected != null) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              applies ? '待确认 · ${rows.length} 条估算区间' : '没有可写入的估算区间',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          for (final warning in selected.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(warning, style: const TextStyle(color: archiveMuted)),
            ),
          const SizedBox(height: 8),
        ],
      ],
    );
    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 4,
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(hasMissing ? '取消' : '关闭'),
          ),
          if (hasMissing)
            FilledButton(
              onPressed: applies ? apply : preview,
              child: Text(applies ? '确认补全' : '预览估算'),
            ),
        ],
      ),
    );
    final body = LayoutBuilder(
      builder: (context, box) {
        final scrollFooter =
            box.maxHeight <
            190 * MediaQuery.textScalerOf(context).scale(16) / 16;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    sliver: SliverToBoxAdapter(child: header),
                  ),
                  if (rows != null)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverList.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final r = rows[i];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Divider(height: 1, color: archiveLine),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_date(r.date)}  ${_time(r.date)} · ${_duration(r.seconds)}',
                                      style: const TextStyle(
                                        color: archiveMuted,
                                      ),
                                    ),
                                    Text(
                                      '${_num(r.start)} → ${_num(r.end)} ${_unit(widget.book)}',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  if (scrollFooter) SliverToBoxAdapter(child: footer),
                ],
              ),
            ),
            if (!scrollFooter) ...[
              const Divider(height: 1, color: archiveLine),
              footer,
            ],
          ],
        );
      },
    );
    if (compact) {
      return Scaffold(
        appBar: AppBar(title: const Text('自动补全进度')),
        body: SafeArea(child: body),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Text(
            '自动补全进度',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
          ),
        ),
        const Divider(height: 1, color: archiveLine),
        Expanded(child: body),
      ],
    );
  }
}
