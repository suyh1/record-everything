part of 'book_detail.dart';

Future<bool?> _showRecordForm(
  BuildContext context,
  BookStore store,
  Book book,
  ReadingRound round,
  ReadingRecord? existing,
  ReadingTimer? timer, {
  required bool finish,
}) {
  Widget buildForm([ScrollController? controller]) => _RecordForm(
    store: store,
    book: book,
    round: round,
    existing: existing,
    timer: timer,
    quickFinish: finish,
    scrollController: controller,
  );
  if (_touch(context)) {
    return showArchiveAnchoredSheet<bool>(
      context: context,
      initialSize: finish ? .45 : .68,
      builder: (_, controller) => buildForm(controller),
    );
  }
  return showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: archivePaper,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: buildForm(),
      ),
    ),
  );
}

class _RecordForm extends StatefulWidget {
  const _RecordForm({
    required this.store,
    required this.book,
    required this.round,
    this.existing,
    this.timer,
    required this.quickFinish,
    this.scrollController,
  });
  final BookStore store;
  final Book book;
  final ReadingRound round;
  final ReadingRecord? existing;
  final ReadingTimer? timer;
  final bool quickFinish;
  final ScrollController? scrollController;
  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  late DateTime date;
  late bool finished;
  bool manuallyMarked = false;
  bool saving = false;
  String? error;
  late final TextEditingController start, end, minutes, seconds, note;

  @override
  void initState() {
    super.initState();
    final item = widget.existing;
    date = item?.date ?? widget.timer?.startedAt ?? DateTime.now();
    finished = item?.finished ?? false;
    final previous = widget.store
        .progress(widget.book.id, roundId: widget.round.id)
        .current;
    start = TextEditingController(
      text: item == null
          ? _num(previous)
          : item.start == null
          ? ''
          : _num(item.start!),
    );
    end = TextEditingController(
      text: item?.end == null ? '' : _num(item!.end!),
    );
    final duration = item?.seconds ?? widget.timer?.elapsed().inSeconds ?? 0;
    minutes = TextEditingController(
      text: duration == 0 ? '' : (duration ~/ 60).toString(),
    );
    seconds = TextEditingController(
      text: duration % 60 == 0 ? '' : (duration % 60).toString(),
    );
    note = TextEditingController(text: item?.note);
  }

  @override
  void dispose() {
    for (final c in [start, end, minutes, seconds, note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(math.min(1970, date.year)),
      lastDate: date.isAfter(today) ? date : today,
    );
    if (picked != null && mounted) {
      setState(
        () => date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          date.hour,
          date.minute,
        ),
      );
    }
  }

  Future<void> pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(date),
    );
    if (picked != null && mounted) {
      setState(
        () => date = DateTime(
          date.year,
          date.month,
          date.day,
          picked.hour,
          picked.minute,
        ),
      );
    }
  }

  double? parsePosition(TextEditingController field) {
    final text = field.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    final book = widget.book;
    final lower = book.firstPosition;
    final upper = book.lastPosition;
    if (value == null ||
        !value.isFinite ||
        value < lower ||
        (upper != null && value > upper) ||
        (book.unit != BookUnit.percent && value != value.roundToDouble())) {
      throw FormatException(
        upper == null
            ? '请输入不小于 $lower 的有效位置。'
            : '位置须在 $lower 至 ${_num(upper)} 之间。',
      );
    }
    return value;
  }

  void save() {
    if (saving) return;
    try {
      if (widget.quickFinish) {
        widget.store.setStatus(widget.book.id, BookStatus.finished, date: date);
      } else {
        final from = parsePosition(start);
        final to = parsePosition(end);
        if (to != null && from == null) throw const FormatException('请填写起始位置。');
        if (to != null && from != null && to < from) {
          throw const FormatException('结束位置不能早于起始位置。');
        }
        final minText = minutes.text.trim();
        final secText = seconds.text.trim();
        final min = int.tryParse(minText.isEmpty ? '0' : minText);
        final sec = int.tryParse(secText.isEmpty ? '0' : secText);
        if (min == null || sec == null || min < 0 || sec < 0 || sec > 59) {
          throw const FormatException('分钟须为非负整数，秒数须为 0 至 59。');
        }
        final duration = min * 60 + sec;
        if (to == null &&
            duration == 0 &&
            !finished &&
            note.text.trim().isEmpty &&
            widget.timer == null) {
          throw const FormatException('请填写阅读时长、进度或心得。');
        }
        final spanStart = to == null ? null : from;
        if (widget.timer != null) {
          widget.store.finishTimer(
            bookId: widget.book.id,
            date: date,
            start: spanStart,
            end: to,
            note: note.text,
            finished: finished,
          );
        } else {
          widget.store.saveRecord(
            id: widget.existing?.id,
            bookId: widget.book.id,
            roundId: widget.round.id,
            date: date,
            start: spanStart,
            end: to,
            seconds: duration,
            note: note.text,
            finished: finished,
          );
        }
      }
      saving = true;
      Navigator.pop(context, true);
    } on Object catch (e) {
      setState(() => error = _error(e));
    }
  }

  void suggestFinish(String text) {
    if (manuallyMarked) return;
    final total = widget.book.lastPosition;
    final suggested = total != null && double.tryParse(text.trim()) == total;
    if (suggested != finished) setState(() => finished = suggested);
  }

  @override
  Widget build(BuildContext context) {
    final timer = widget.timer;
    final heading = widget.quickFinish
        ? '快速读完'
        : widget.existing != null
        ? '修改阅读记录'
        : timer == null
        ? '补录阅读'
        : '保存计时记录';
    final unit = _unit(widget.book);
    Widget field(
      String key,
      String label,
      TextEditingController controller, {
      bool decimal = false,
      ValueChanged<String>? change,
    }) => TextField(
      key: ValueKey(key),
      controller: controller,
      onChanged: change,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(labelText: label),
    );
    Widget pair(Widget left, Widget right) => LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(15) * 14) {
          return Column(children: [left, const SizedBox(height: 8), right]);
        }
        return Row(
          children: [
            Expanded(child: left),
            const SizedBox(width: 12),
            Expanded(child: right),
          ],
        );
      },
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): save,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context, false),
      },
      child: Focus(
        autofocus: !_touch(context),
        skipTraversal: true,
        child: SingleChildScrollView(
          controller: widget.scrollController,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              heading,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.book.title} · 第 ${widget.round.number} 遍',
              style: const TextStyle(color: archiveMuted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: timer == null ? pickDate : null,
                  icon: const Icon(Icons.calendar_today_outlined, size: 17),
                  label: Text(_date(date)),
                ),
                if (!widget.quickFinish)
                  TextButton.icon(
                    onPressed: timer == null ? pickTime : null,
                    icon: const Icon(Icons.access_time, size: 17),
                    label: Text(_time(date)),
                  ),
              ],
            ),
            if (widget.quickFinish)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text('将所选日期记为本遍读完日。'),
              )
            else ...[
              const SizedBox(height: 8),
              if (widget.existing?.estimated == true)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    '当前区间为估算值。修改起止位置后，将作为手填区间保留。',
                    style: TextStyle(color: archiveMuted),
                  ),
                ),
              pair(
                field(
                  'record-start',
                  '起始位置（$unit）',
                  start,
                  decimal: widget.book.unit == BookUnit.percent,
                ),
                field(
                  'record-end',
                  '结束位置（$unit）',
                  end,
                  decimal: widget.book.unit == BookUnit.percent,
                  change: suggestFinish,
                ),
              ),
              const SizedBox(height: 16),
              if (timer != null)
                Text(
                  '计时时长  ${_duration(timer.elapsed().inSeconds)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                )
              else
                pair(
                  field('record-minutes', '阅读分钟', minutes),
                  field('record-seconds', '秒（0–59）', seconds),
                ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('record-note'),
                controller: note,
                minLines: 1,
                maxLines: 5,
                decoration: const InputDecoration(labelText: '本次心得'),
              ),
              CheckboxListTile(
                value: finished,
                onChanged: (value) => setState(() {
                  manuallyMarked = true;
                  finished = value ?? false;
                }),
                title: const Text('本遍已读完'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  key: const ValueKey('save-reading'),
                  onPressed: save,
                  child: Text(widget.quickFinish ? '标记读完' : '保存记录'),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}
