import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException, sqlite3;

import 'library.dart';

const ink = Color(0xff183c35);
const paper = Color(0xfff6f8f4);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Noto Sans SC',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  await openLibrary();
}

Future<void> openLibrary() async {
  final smoke = Platform.environment['RECORD_EVERYTHING_SMOKE'] == '1';
  try {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final library = Library(sqlite3.open('${dir.path}/library.sqlite3'));
    runApp(ArchiveApp(home: LibraryPage(library: library)));
    if (smoke) {
      await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
      library.all();
      library.db.close();
      exit(0);
    }
  } catch (e) {
    if (smoke) {
      stderr.writeln(e);
      exit(1);
    }
    runApp(
      ArchiveApp(
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('资料库读取失败，请检查可用空间和目录权限。'),
                TextButton(onPressed: openLibrary, child: const Text('重试')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ArchiveApp extends StatelessWidget {
  const ArchiveApp({super.key, required this.home});
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Record Everything',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      fontFamily: 'Archive Sans',
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff236859)),
      scaffoldBackgroundColor: paper,
    ),
    home: home,
  );
}

extension on Medium {
  IconData get icon => switch (this) {
    Medium.book => Icons.menu_book_rounded,
    Medium.screen => Icons.movie_outlined,
    Medium.game => Icons.sports_esports_outlined,
  };
  Color get tint => switch (this) {
    Medium.book => const Color(0xffeed787),
    Medium.screen => const Color(0xffd5e6f2),
    Medium.game => const Color(0xffe4dcf1),
  };
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.library});
  final Library library;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  Medium? filter;
  late List<Entry> entries = widget.library.all();

  Future<void> edit([Entry? entry]) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => EntryEditor(
        library: widget.library,
        entry: entry,
        medium: entry?.medium ?? filter ?? Medium.book,
      ),
    );
    if (changed == true && mounted) {
      setState(() => entries = widget.library.all());
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = entries
        .where((e) => filter == null || e.medium == filter)
        .toList();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: LayoutBuilder(
              builder: (context, box) {
                final compact = box.maxWidth < 600;
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 16 : 44,
                    compact ? 20 : 44,
                    compact ? 16 : 44,
                    8,
                  ),
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Container(
                          padding: EdgeInsets.all(compact ? 20 : 32),
                          decoration: BoxDecoration(
                            color: ink,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.inventory_2_outlined,
                                    color: Colors.white70,
                                    size: 18,
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Record Everything',
                                    style: TextStyle(color: Colors.white70),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              const Text(
                                '我的资料库',
                                style: TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final m in Medium.values)
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: m.tint,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(10),
                                              bottom: Radius.circular(3),
                                            ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 7,
                                        ),
                                        child: Text(
                                          '${m.label}  ${entries.where((e) => e.medium == m).length}',
                                          style: const TextStyle(color: ink),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 28, bottom: 14),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              const Text(
                                '馆藏目录',
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              FilledButton.icon(
                                onPressed: () => edit(),
                                icon: const Icon(Icons.add),
                                label: const Text('添加作品'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final m in <Medium?>[null, ...Medium.values])
                              ChoiceChip(
                                showCheckmark: false,
                                label: Text(m?.label ?? '全部'),
                                selected: filter == m,
                                onSelected: (_) => setState(() => filter = m),
                              ),
                          ],
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 16)),
                      if (visible.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                entries.isEmpty ? '从「添加作品」开始收藏。' : '这个分类还没有作品。',
                              ),
                            ),
                          ),
                        ),
                      SliverList.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final e = visible[i];
                          return Column(
                            children: [
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 2,
                                ),
                                leading: CircleAvatar(
                                  backgroundColor: e.medium.tint,
                                  foregroundColor: ink,
                                  child: Icon(e.medium.icon),
                                ),
                                title: Text(
                                  e.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  e.note.isEmpty ? e.medium.label : e.note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => edit(e),
                              ),
                              const Divider(height: 1),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    super.key,
    required this.library,
    required this.medium,
    this.entry,
  });
  final Library library;
  final Medium medium;
  final Entry? entry;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  late final title = TextEditingController(text: widget.entry?.title);
  late final note = TextEditingController(text: widget.entry?.note);
  late Medium medium = widget.medium;
  String? error;

  @override
  void dispose() {
    title.dispose();
    note.dispose();
    super.dispose();
  }

  void save() {
    if (title.text.trim().isEmpty) {
      setState(() => error = '请输入作品标题。');
      return;
    }
    try {
      widget.library.save(medium, title.text, note.text, id: widget.entry?.id);
      Navigator.pop(context, true);
    } on SqliteException {
      setState(() => error = '保存失败，请检查可用空间后重试。');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.entry == null ? '添加作品' : '编辑作品'),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final m in Medium.values)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(m.label),
                  selected: m == medium,
                  onSelected: (_) => setState(() => medium = m),
                ),
            ],
          ),
          TextField(
            controller: title,
            autofocus: true,
            decoration: const InputDecoration(labelText: '标题'),
          ),
          TextField(
            controller: note,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(labelText: '备注'),
          ),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: save, child: const Text('保存')),
    ],
  );
}
