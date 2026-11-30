import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'book_note_store.dart';

Future<void> showNoteReview(
  BuildContext context,
  BookNotes store, {
  int? bookId,
  required bool quiz,
}) async {
  await Navigator.push(
    context,
    archiveRoute<void>(
      context,
      (_) => _Review(store: store, bookId: bookId, quiz: quiz),
    ),
  );
}

class _Review extends StatefulWidget {
  const _Review({
    required this.store,
    required this.bookId,
    required this.quiz,
  });
  final BookNotes store;
  final int? bookId;
  final bool quiz;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late final pool = widget.store.list(
    bookId: widget.bookId,
    kind: BookNoteKind.excerpt,
  );
  final chosenBooks = <int>{};
  final included = <String>{};
  final excluded = <String>{};
  final answer = TextEditingController();
  Timer? _persistDebounce;
  bool _persistErrorShown = false;
  var months = 0;
  var limit = 8;
  var index = 0;
  var known = 0;
  var revealed = false;
  List<BookNote>? cards;
  final today = DateTime.now();

  @override
  void initState() {
    super.initState();
    final saved = widget.store.reviewState(widget.bookId, widget.quiz);
    if (saved == null) return;
    final data = saved.data;
    final availableBooks = {for (final note in pool) note.bookId};
    chosenBooks.addAll(
      ((data['bookIds'] as List?) ?? const []).whereType<int>().where(
        availableBooks.contains,
      ),
    );
    included.addAll(
      ((data['include'] as List?) ?? const []).whereType<String>(),
    );
    excluded.addAll(
      ((data['exclude'] as List?) ?? const []).whereType<String>(),
    );
    months = const [0, 1, 3, 6, 12].contains(data['months'])
        ? data['months'] as int
        : 0;
    limit = const [8, 12, 16, 24].contains(data['limit'])
        ? data['limit'] as int
        : 8;
    if (saved.day != noteDay(today) || data['cards'] == null) return;
    final ids = (data['cards'] as List).cast<int>();
    final entries = {for (final note in pool) note.id: note};
    cards = [
      for (final id in ids)
        if (entries[id] != null) entries[id]!,
    ];
    final oldIndex = ((data['index'] as int?) ?? 0).clamp(0, ids.length);
    index = ids.take(oldIndex).where(entries.containsKey).length;
    known = ((data['known'] as int?) ?? 0).clamp(0, index);
    if (oldIndex < ids.length && entries.containsKey(ids[oldIndex])) {
      revealed = data['revealed'] == true;
      answer.text = data['answer'] as String? ?? '';
    }
  }

  void persist() {
    _persistDebounce?.cancel();
    _persistDebounce = null;
    try {
      widget.store.saveReviewState(widget.bookId, widget.quiz, today, {
        'bookIds': chosenBooks.toList(),
        'include': included.toList(),
        'exclude': excluded.toList(),
        'months': months,
        'limit': limit,
        'cards': cards?.map((n) => n.id).toList(),
        'index': index,
        'known': known,
        'revealed': revealed,
        'answer': answer.text,
      });
      _persistErrorShown = false;
    } catch (_) {
      if (mounted && !_persistErrorShown) {
        _persistErrorShown = true;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('本次回顾进度未能保存。')));
      }
    }
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 350), persist);
  }

  void change(VoidCallback update) {
    setState(update);
    persist();
  }

  @override
  void dispose() {
    if (_persistDebounce?.isActive == true) {
      _persistDebounce!.cancel();
      try {
        widget.store.saveReviewState(widget.bookId, widget.quiz, today, {
          'bookIds': chosenBooks.toList(),
          'include': included.toList(),
          'exclude': excluded.toList(),
          'months': months,
          'limit': limit,
          'cards': cards?.map((n) => n.id).toList(),
          'index': index,
          'known': known,
          'revealed': revealed,
          'answer': answer.text,
        });
      } catch (_) {
        // Ignore persistence failure on route teardown.
      }
    }
    answer.dispose();
    super.dispose();
  }

  void start() {
    final items = BookNotes.daily(
      pool,
      day: today,
      bookIds: chosenBooks,
      includeTags: included,
      excludeTags: excluded,
      months: months,
      limit: limit,
    );
    change(() {
      cards = items;
      index = 0;
      known = 0;
      revealed = false;
      answer.clear();
    });
  }

  void next({bool remembered = false}) {
    change(() {
      index++;
      if (remembered) known++;
      revealed = false;
      answer.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final deck = cards;
    final tags = pool.expand((n) => n.tags).toSet().toList()..sort();
    final books = <int, String>{for (final n in pool) n.bookId: n.bookTitle};
    return Scaffold(
      appBar: AppBar(title: Text(widget.quiz ? '答题回顾' : '每日回顾')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (deck == null) ...[
                  Text(
                    '回顾范围',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  if (widget.bookId == null && books.isNotEmpty)
                    ExpansionTile(
                      title: const Text('书籍'),
                      subtitle: Text(
                        chosenBooks.isEmpty
                            ? '全部有书摘的书籍'
                            : '已选 ${chosenBooks.length} 本',
                      ),
                      children: [
                        for (final book in books.entries)
                          CheckboxListTile(
                            value: chosenBooks.contains(book.key),
                            title: Text(book.value),
                            onChanged: (v) => change(() {
                              if (v == true) {
                                chosenBooks.add(book.key);
                              } else {
                                chosenBooks.remove(book.key);
                              }
                            }),
                          ),
                      ],
                    ),
                  if (tags.isNotEmpty) ...[
                    ExpansionTile(
                      title: const Text('包含标签'),
                      subtitle: Text(
                        included.isEmpty ? '不限' : included.join('、'),
                      ),
                      children: [
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final t in tags)
                              FilterChip(
                                label: Text(t),
                                selected: included.contains(t),
                                onSelected: (v) => change(() {
                                  if (v) {
                                    included.add(t);
                                    excluded.remove(t);
                                  } else {
                                    included.remove(t);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                    ExpansionTile(
                      title: const Text('排除标签'),
                      subtitle: Text(
                        excluded.isEmpty ? '无' : excluded.join('、'),
                      ),
                      children: [
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final t in tags)
                              FilterChip(
                                label: Text(t),
                                selected: excluded.contains(t),
                                onSelected: (v) => change(() {
                                  if (v) {
                                    excluded.add(t);
                                    included.remove(t);
                                  } else {
                                    excluded.remove(t);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: months,
                    decoration: const InputDecoration(labelText: '摘录时间范围'),
                    items: [
                      for (final m in [0, 1, 3, 6, 12])
                        DropdownMenuItem(
                          value: m,
                          child: Text(m == 0 ? '全部时间' : '最近 $m 个月'),
                        ),
                    ],
                    onChanged: (v) => change(() => months = v!),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: limit,
                    decoration: const InputDecoration(labelText: '每日最多条数'),
                    items: [
                      for (final n in [8, 12, 16, 24])
                        DropdownMenuItem(value: n, child: Text('$n 条')),
                    ],
                    onChanged: (v) => change(() => limit = v!),
                  ),
                  const SizedBox(height: 20),
                  if (pool.isEmpty) const Text('先保存一条书摘，即可在这里回顾。'),
                  FilledButton(
                    onPressed: pool.isEmpty ? null : start,
                    child: Text(widget.quiz ? '开始答题' : '开始回顾'),
                  ),
                ] else if (deck.isEmpty) ...[
                  const Text('此范围内还没有书摘。'),
                  TextButton(
                    onPressed: () => change(() => cards = null),
                    child: const Text('调整范围'),
                  ),
                ] else if (index >= deck.length) ...[
                  Text(
                    widget.quiz ? '本轮答题完成' : '今日回顾完成',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.quiz
                        ? '共 ${deck.length} 题，已记住 $known 题。'
                        : '共回顾 ${deck.length} 条书摘。',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => change(() => cards = null),
                    child: const Text('重新选择'),
                  ),
                ] else ...[
                  Text(
                    '${index + 1} / ${deck.length}',
                    style: const TextStyle(
                      color: archiveAccent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (index + 1) / deck.length,
                    semanticsLabel: '今日回顾进度',
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: archiveSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: archiveLine),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '《${deck[index].bookTitle}》',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (deck[index].location.isNotEmpty)
                              deck[index].location,
                            noteDay(deck[index].date),
                          ].join(' · '),
                          style: const TextStyle(color: archiveMuted),
                        ),
                        const Divider(height: 28),
                        if (widget.quiz && !revealed)
                          Text(
                            _prompt(deck[index]),
                            style: Theme.of(context).textTheme.headlineSmall,
                          )
                        else ...[
                          SelectableText(
                            deck[index].body,
                            style: const TextStyle(
                              fontSize: 21,
                              height: 1.65,
                              color: archiveInk,
                            ),
                          ),
                          if (deck[index].comment.isNotEmpty) ...[
                            const Divider(height: 28),
                            const Text(
                              '当时的想法',
                              style: TextStyle(
                                color: archiveMuted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(deck[index].comment),
                          ],
                          if (deck[index].tags.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Text(
                                deck[index].tags.map((s) => '#$s').join('  '),
                                style: const TextStyle(color: archiveAccent),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (widget.quiz && !revealed) ...[
                    TextField(
                      controller: answer,
                      onChanged: (_) => _schedulePersist(),
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(labelText: '我的回答（可选）'),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => change(() => revealed = true),
                      child: const Text('查看原文'),
                    ),
                  ] else ...[
                    if (widget.quiz && answer.text.trim().isNotEmpty) ...[
                      const Divider(),
                      Text('我的回答 · ${answer.text.trim()}'),
                    ],
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (widget.quiz)
                          OutlinedButton(
                            onPressed: next,
                            child: const Text('还需温习'),
                          ),
                        FilledButton(
                          onPressed: () => next(remembered: widget.quiz),
                          child: Text(
                            widget.quiz
                                ? '记住了'
                                : index + 1 == deck.length
                                ? '完成回顾'
                                : '下一条',
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _prompt(BookNote note) {
    final text = note.body.characters;
    if (text.length > 8) {
      final first = text.take((text.length ~/ 3).clamp(3, 20)).toString();
      return '“$first……”后面写了什么？';
    }
    return note.location.isEmpty
        ? '你在这本书里摘录了哪一句？'
        : '你在“${note.location}”摘录了哪一句？';
  }
}
