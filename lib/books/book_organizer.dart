import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'book_catalog.dart';
import 'book_store.dart';

class BookOrganizer extends StatefulWidget {
  const BookOrganizer({super.key, required this.store});
  final BookStore store;

  @override
  State<BookOrganizer> createState() => _BookOrganizerState();
}

class _BookOrganizerState extends State<BookOrganizer> {
  late final catalog = BookCatalog(widget.store);
  BookFacet facet = BookFacet.shelf;
  late var books = widget.store.books(includeCovers: false);

  void update(void Function() action) {
    try {
      action();
      setState(() => books = widget.store.books(includeCovers: false));
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } on StateError catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未能更新，请重试。')));
    }
  }

  Future<void> nameGroup([String? oldName]) async {
    var value = oldName ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          oldName == null ? '新建${facet.label}' : '重命名或合并${facet.label}',
        ),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          onChanged: (s) => value = s,
          decoration: InputDecoration(
            labelText: '${facet.label}名称',
            helperText: oldName == null ? null : '使用已有名称可合并归类。',
          ),
          onFieldSubmitted: (s) => Navigator.pop(ctx, s),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    update(
      () => oldName == null
          ? catalog.add(facet, result)
          : catalog.rename(facet, oldName, result),
    );
  }

  Future<void> remove(String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('移除${facet.label}「$name」？'),
        content: const Text('书籍、打卡和笔记都会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) update(() => catalog.rename(facet, name, null));
  }

  Future<void> members(String name) async {
    final was = {
      for (final b in books)
        if (facet.valuesFor(b).contains(name)) b.id,
    };
    final selected = await Navigator.push<Set<int>>(
      context,
      archiveRoute<Set<int>>(
        context,
        (_) => _Members(name: name, books: books, initial: was),
      ),
    );
    if (mounted && selected != null) {
      update(() => catalog.setMembers(facet, name, was, selected));
    }
  }

  Future<void> copyVolume(String series) async {
    final available = books.where((b) => b.series == series).toList();
    if (available.isEmpty) return;
    var original = available.first;
    var title = '';
    var start = 0;
    int? end;
    String? error;
    final copied = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('复制为新分册'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<Book>(
                isExpanded: true,
                value: original,
                items: [
                  for (final b in available)
                    DropdownMenuItem(
                      value: b,
                      child: Text(b.title, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (b) {
                  if (b != null) {
                    refresh(() {
                      original = b;
                      start = 0;
                      end = null;
                      error = null;
                    });
                  }
                },
              ),
              TextField(
                decoration: const InputDecoration(labelText: '新分册书名'),
                onChanged: (s) => title = s,
              ),
              if (original.unit != BookUnit.percent) ...[
                TextField(
                  key: ValueKey('copy-start-${original.id}'),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '电子合订本中的起始位置',
                    hintText: '0',
                  ),
                  onChanged: (s) =>
                      start = s.trim().isEmpty ? 0 : int.tryParse(s.trim()) ?? -1,
                ),
                TextField(
                  key: ValueKey('copy-end-${original.id}'),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '结束位置（选填）'),
                  onChanged: (s) =>
                      end = s.trim().isEmpty ? null : int.tryParse(s.trim()) ?? -1,
                ),
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  catalog.copyVolume(original, title, start: start, end: end);
                  Navigator.pop(ctx, true);
                } on FormatException catch (e) {
                  refresh(() => error = e.message);
                } on StateError catch (e) {
                  refresh(() => error = e.message);
                } catch (_) {
                  refresh(() => error = '无法添加分册，请检查填写的内容。');
                }
              },
              child: const Text('添加分册'),
            ),
          ],
        ),
      ),
    );
    if (mounted && copied == true) {
      setState(() => books = widget.store.books(includeCovers: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = catalog.names(facet, books);
    return Scaffold(
      appBar: AppBar(title: const Text('整理书库')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    for (final group in BookFacet.values)
                      ChoiceChip(
                        label: Text(group.label),
                        selected: facet == group,
                        onSelected: (_) => setState(() => facet = group),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${facet.label} · ${names.length}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => nameGroup(),
                      icon: const Icon(Icons.add),
                      label: const Text('新建'),
                    ),
                  ],
                ),
                const Divider(),
                if (names.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      '新建${facet.label}，再选择要归入的书籍。',
                      style: const TextStyle(color: archiveMuted),
                    ),
                  ),
                for (final name in names)
                  Builder(
                    builder: (context) {
                      final count = books
                          .where((b) => facet.valuesFor(b).contains(name))
                          .length;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(name),
                        subtitle: Text('$count 本书'),
                        onTap: () => members(name),
                        trailing: PopupMenuButton<String>(
                          tooltip: '管理$name',
                          onSelected: (value) {
                            switch (value) {
                              case 'rename':
                                nameGroup(name);
                              case 'remove':
                                remove(name);
                              case 'members':
                                members(name);
                              case 'volume':
                                copyVolume(name);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'members',
                              child: Text('选择书籍'),
                            ),
                            const PopupMenuItem(
                              value: 'rename',
                              child: Text('重命名或合并'),
                            ),
                            if (facet == BookFacet.series && count > 0)
                              const PopupMenuItem(
                                value: 'volume',
                                child: Text('复制分册'),
                              ),
                            const PopupMenuItem(
                              value: 'remove',
                              child: Text('移除归类'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Members extends StatefulWidget {
  const _Members({
    required this.name,
    required this.books,
    required this.initial,
  });
  final String name;
  final List<Book> books;
  final Set<int> initial;
  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  late final selected = {...widget.initial};
  var query = '';
  @override
  Widget build(BuildContext context) {
    final shown = widget.books
        .where(
          (b) => '${b.title} ${b.author}'.toLowerCase().contains(
            query.trim().toLowerCase(),
          ),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, selected),
            child: const Text('保存'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    decoration: const InputDecoration(
                      labelText: '搜索书名或作者',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (s) => setState(() => query = s),
                  ),
                ),
                Row(
                  children: [
                    const SizedBox(width: 16),
                    Expanded(child: Text('已选 ${selected.length} 本')),
                    TextButton(
                      onPressed: shown.isEmpty
                          ? null
                          : () => setState(
                              () => selected.addAll(shown.map((b) => b.id)),
                            ),
                      child: const Text('选择全部结果'),
                    ),
                  ],
                ),
                if (shown.isEmpty) const Text('没有匹配的书籍'),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final b = shown[i];
                      return CheckboxListTile(
                        title: Text(b.title),
                        subtitle: b.author.isEmpty ? null : Text(b.author),
                        value: selected.contains(b.id),
                        onChanged: (on) => setState(() {
                          if (on == true) {
                            selected.add(b.id);
                          } else {
                            selected.remove(b.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
