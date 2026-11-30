import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' show Database, SqliteException, sqlite3;

import 'archive_style.dart';
import 'archive_settings.dart';
import 'books/book_detail.dart';
import 'books/book_editor.dart';
import 'books/book_overlay.dart';
import 'books/book_shelf.dart';
import 'books/book_store.dart';
import 'books/book_stats.dart';
import 'books/book_widget.dart';
import 'desktop_library.dart';
import 'entry_editor.dart';
import 'games/game_detail_page.dart';
import 'games/game_lookup.dart';
import 'games/game_store.dart';
import 'poster_shelf.dart';
import 'library.dart';
import 'library_bento.dart';
import 'mobile_library.dart';
import 'screen/poster_lookup.dart';
import 'screen/screen_shelf.dart';
import 'screen/screen_detail_page.dart';
import 'screen/screen_store.dart';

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
  Database? database;
  try {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    database = sqlite3.open('${dir.path}/library.sqlite3');
    database.execute('PRAGMA journal_mode = WAL');
    database.execute('PRAGMA busy_timeout = 5000');
    database.execute('PRAGMA foreign_keys = ON');
    final library = Library(database);
    final books = BookStore(library);
    runApp(
      ArchiveApp(
        key: ObjectKey(library),
        library: library,
        home: LibraryPage(
          library: library,
          bookStore: books,
          initialEntries: library.all(),
        ),
      ),
    );
    if (smoke) {
      await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
      library.all();
      library.db.close();
      exit(0);
    }
  } catch (e) {
    database?.close();
    if (smoke) {
      stderr.writeln(e);
      exit(1);
    }
    runApp(const ArchiveApp(home: _LibraryUnavailable()));
  }
}

class _LibraryUnavailable extends StatefulWidget {
  const _LibraryUnavailable();

  @override
  State<_LibraryUnavailable> createState() => _LibraryUnavailableState();
}

class _LibraryUnavailableState extends State<_LibraryUnavailable> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await openLibrary();
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ArchiveBrandMark(size: 48),
              const SizedBox(height: 16),
              Text('无法打开资料库', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text('请检查可用空间和目录权限，然后重试。', textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _retrying ? null : _retry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ArchiveApp extends StatefulWidget {
  const ArchiveApp({super.key, required this.home, this.library});
  final Widget home;
  final Library? library;

  @override
  State<ArchiveApp> createState() => _ArchiveAppState();
}

class _LibraryNavigation extends NavigatorObserver {
  Route<dynamic>? top;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
  }
}

class _ArchiveAppState extends State<ArchiveApp> {
  final _navigation = _LibraryNavigation();
  late bool _reduceMotion = widget.library?.reduceMotion ?? false;
  final _messages = GlobalKey<ScaffoldMessengerState>();

  void _changeMotion(bool reduced) {
    try {
      widget.library?.reduceMotion = reduced;
      setState(() => _reduceMotion = reduced);
    } on SqliteException {
      _messages.currentState?.showSnackBar(
        const SnackBar(content: Text('动效设置保存失败，请重试。')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Record Everything',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    scaffoldMessengerKey: _messages,
    navigatorObservers: [_navigation],
    theme: ThemeData(
      fontFamily: 'Archive Sans',
      colorScheme: ColorScheme.fromSeed(seedColor: archiveAccent).copyWith(
        primary: archiveAccent,
        onPrimary: Colors.white,
        surface: archiveSurface,
        onSurface: archiveInk,
        onSurfaceVariant: archiveMuted,
        surfaceContainerHighest: const Color(0xffeeede8),
        outline: const Color(0xff888781),
        outlineVariant: archiveLine,
      ),
      scaffoldBackgroundColor: archivePaper,
      dividerColor: archiveLine,
      focusColor: archiveAccent.withValues(alpha: .16),
      appBarTheme: const AppBarTheme(
        backgroundColor: archivePaper,
        foregroundColor: archiveInk,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: archivePaper,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: archiveLine),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: archivePaper,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: Color(0xffb5b3ac),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: archiveInk,
          side: const BorderSide(color: archiveLine),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: archiveSurface,
        selectedColor: const Color(0xfff4e3db),
        side: const BorderSide(color: archiveLine),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        labelStyle: const TextStyle(
          fontFamily: 'Archive Sans',
          fontSize: 14,
          color: archiveInk,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: 'Archive Sans',
          fontSize: 14,
          color: archiveAccent,
          fontWeight: FontWeight.w700,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: archiveSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: archiveLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: archiveLine),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: archiveInk, width: 1.3),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: archiveInk,
          foregroundColor: archiveSurface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: archiveInk,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(
          fontFamily: 'Archive Sans',
          fontSize: 13,
          color: archiveSurface,
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: archiveAccent,
        selectionColor: archiveAccent.withValues(alpha: .18),
        selectionHandleColor: archiveAccent,
      ),
    ),
    builder: (context, child) {
      final media = MediaQuery.of(context);
      final systemReduced = media.disableAnimations || media.reduceMotion;
      final reduced = systemReduced || _reduceMotion;
      return ArchiveMotion(
        reduced: reduced,
        systemReduced: systemReduced,
        onChanged: _changeMotion,
        child: MediaQuery(
          data: media.copyWith(
            disableAnimations: reduced,
            reduceMotion: reduced,
          ),
          child: child!,
        ),
      );
    },
    home: widget.home,
  );
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.library,
    this.initialEntries,
    this.bookStore,
    this.gameLookup = const GameLookup(),
  }) : _isWidgetShelf = false;

  LibraryPage._widgetShelf(BookStore store)
    : library = store.library,
      initialEntries = null,
      gameLookup = const GameLookup(),
      bookStore = store,
      _isWidgetShelf = true;
  final bool _isWidgetShelf;
  final BookStore? bookStore;
  final GameLookup gameLookup;
  final Library library;
  final List<Entry>? initialEntries;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> with WidgetsBindingObserver {
  Medium? _filter;
  late List<Entry> _entries = widget.initialEntries ?? widget.library.all();
  bool _editing = false;
  late final BookStore _books = widget.bookStore ?? BookStore(widget.library);
  late final _games = GameStore(widget.library);
  late Map<int, GameRun> _gameRuns = _games.catalog();
  late final _screens = ScreenStore(widget.library);
  late Map<int, ScreenInfo> _screenDetails = _screens.catalog();
  late final _posters = PosterLookup(
    savedToken: _screens.savedToken,
    persistToken: _screens.rememberToken,
  );
  final _covers = <int, Uint8List?>{};
  final _staleCovers = <int>{};
  final _bookSearchFocus = FocusNode();
  int _revision = 0;
  static const _settingsMenu = MethodChannel('record_everything/settings');

  Future<void> _openSettings() async {
    final observer = Navigator.of(context).widget.observers
        .whereType<_LibraryNavigation>()
        .firstOrNull;
    if (observer?.top?.settings.name == archiveSettingsRoute) return;
    await showArchiveSettings(context, _posters, mobile: _mobile);
  }

  @override
  void initState() {
    super.initState();
    if (widget._isWidgetShelf) return;
    if (Platform.isMacOS) {
      _settingsMenu.setMethodCallHandler((call) async {
        if (call.method == 'open' && mounted) await _openSettings();
      });
    }
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ReadingHomeWidget.attach(_openWidget);
      ReadingHomeWidget.sync(_books);
    });
  }

  Future<void> _openWidget(bool statistics) async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final top = navigator.widget.observers
        .whereType<_LibraryNavigation>()
        .firstOrNull
        ?.top;
    final visible = top?.settings.name;
    const widgetStats = '/widget/reading-stats';
    const widgetShelf = '/widget/reading-shelf';
    final requested = statistics ? widgetStats : widgetShelf;
    if (visible == requested || (statistics && visible == bookStatsRouteName)) {
      return;
    }

    if (ModalRoute.of(context)?.isCurrent == true) {
      _select(Medium.book);
      if (statistics) {
        await showBookStats(context, _books);
        _refresh();
      }
      return;
    }
    // The ordinary statistics route is opened from the shelf. Returning to it
    // preserves the shelf's filter, scroll position and any underlying draft.
    if (!statistics && visible == bookStatsRouteName) {
      navigator.pop();
      return;
    }

    final route = MaterialPageRoute<void>(
      settings: RouteSettings(name: requested),
      builder: (_) => statistics
          ? BookStatsPage(store: _books)
          : LibraryPage._widgetShelf(_books),
    );
    // A shortcut may switch between its two destinations. Any editor, dialog
    // or detail page underneath stays mounted and is available with Back.
    if (visible == widgetStats || visible == widgetShelf) {
      await navigator.pushReplacement<void, void>(route);
    } else {
      await navigator.push<void>(route);
    }
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) ReadingHomeWidget.sync(_books);
  }

  @override
  void dispose() {
    _bookSearchFocus.dispose();
    if (!widget._isWidgetShelf) {
      if (Platform.isMacOS) _settingsMenu.setMethodCallHandler(null);
      WidgetsBinding.instance.removeObserver(this);
      ReadingHomeWidget.detach();
    }
    super.dispose();
  }

  Uint8List? _cover(int id) {
    if (_covers.containsKey(id) && !_staleCovers.contains(id)) {
      return _covers[id] = _covers.remove(id);
    }
    final previous = _covers.remove(id);
    _staleCovers.remove(id);
    if (_covers.length >= 40) _covers.remove(_covers.keys.first);
    final fresh = _gameRuns.containsKey(id)
        ? _games.cover(id)
        : _screenDetails.containsKey(id)
        ? _screens.poster(id)
        : _books.db.select('SELECT cover FROM book_detail WHERE book_id=?', [
                id,
              ]).firstOrNull?['cover']
              as Uint8List?;
    return _covers[id] = listEquals(previous, fresh) ? previous : fresh;
  }

  void _refresh([int? changedId]) {
    if (!mounted) return;
    setState(() {
      _entries = widget.library.all();
      _gameRuns = _games.catalog();
      _screenDetails = _screens.catalog();
      if (changedId != null) {
        _staleCovers.add(changedId);
      } else {
        _staleCovers.addAll(_covers.keys);
      }
      _revision++;
    });
    ReadingHomeWidget.sync(_books);
  }

  Future<Medium?> _chooseMedium() => showDialog<Medium>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('添加作品'),
      children: [
        for (final medium in Medium.values)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, medium),
            child: Row(
              children: [
                MediaMark(medium: medium, size: 32),
                const SizedBox(width: 12),
                Text(medium.label),
              ],
            ),
          ),
      ],
    ),
  );

  bool get _mobile => switch (Theme.of(context).platform) {
    TargetPlatform.iOS ||
    TargetPlatform.android ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };

  Future<void> _edit(
    BuildContext anchor, [
    Entry? entry,
    Medium? initialMedium,
  ]) async {
    if (_editing) return;
    _editing = true;
    try {
      final medium =
          entry?.medium ?? initialMedium ?? _filter ?? await _chooseMedium();
      if (!mounted || !anchor.mounted || medium == null) return;
      if (medium == Medium.book) {
        if (entry != null) {
          await showBookDetail(context, _books, entry.id);
        } else {
          final id = await showBookEditor(context, _books);
          if (id != null && mounted) {
            setState(() => _filter = Medium.book);
            await showBookDetail(context, _books, id);
          }
        }
        _refresh();
        return;
      }
      if (medium == Medium.game && entry != null) {
        final page = GameDetailPage(
          entry: entry,
          store: _games,
          mobile: _mobile,
          edit: (origin, work, run, find) => showEntryEditor(
            context: origin,
            anchor: origin,
            library: widget.library,
            screens: _screens,
            posters: _posters,
            screenInfo: const ScreenInfo(),
            games: _games,
            gameLookup: widget.gameLookup,
            gameRun: run,
            findGameOnOpen: find,
            medium: Medium.game,
            mobile: _mobile,
            entry: work,
          ),
        );
        await Navigator.of(context).push<void>(
          MediaQuery.disableAnimationsOf(context)
              ? PageRouteBuilder(
                  pageBuilder: (_, _, _) => page,
                  transitionDuration: Duration.zero,
                  reverseTransitionDuration: Duration.zero,
                )
              : MaterialPageRoute(builder: (_) => page),
        );
        _refresh();
        return;
      }
      if (medium == Medium.screen && entry != null) {
        await _openScreen(entry);
        _refresh();
        return;
      }
      final savedId = await showEntryEditor(
        context: context,
        anchor: anchor,
        library: widget.library,
        screens: _screens,
        games: _games,
        gameLookup: widget.gameLookup,
        posters: _posters,
        screenInfo: _screenDetails[entry?.id] ?? const ScreenInfo(),
        entry: entry,
        medium: medium,
        mobile: _mobile,
      );
      if (savedId != null && mounted) {
        _refresh();
        if (MediaQuery.supportsAnnounceOf(context)) {
          SemanticsService.sendAnnouncement(
            View.of(context),
            entry == null ? '作品已添加' : '修改已保存',
            Directionality.of(context),
          );
        }
        final added = entry == null ? _screens.work(savedId) : null;
        if (added != null &&
            _screenDetails[savedId]?.source.isNotEmpty == true) {
          await _openScreen(added);
          _refresh();
        }
      }
    } finally {
      _editing = false;
    }
  }

  void _select(Medium? medium) => setState(() => _filter = medium);

  Future<void> _openScreen(Entry entry) {
    final page = ScreenDetailPage(
      entry: entry,
      store: _screens,
      posters: _posters,
      mobile: _mobile,
    );
    return Navigator.of(context).push<void>(
      MediaQuery.disableAnimationsOf(context)
          ? PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => page,
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
            )
          : MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  List<ActiveSpotlight> _activeSpotlights() {
    final spotlights = <ActiveSpotlight>[];
    final timer = _books.activeTimer;
    final books = _books.books(includeCovers: false);
    if (timer != null) {
      final timed = books.where((b) => b.id == timer.bookId).firstOrNull;
      final entry = _entries.where((e) => e.id == timer.bookId).firstOrNull;
      if (timed != null && entry != null) {
        final p = _books.progress(timed.id);
        spotlights.add(
          ActiveSpotlight(
            entry: entry,
            badge: timer.running ? '阅读计时中' : '计时已暂停',
            subtitle: [
              if (timed.author.isNotEmpty) timed.author,
              if (p.fraction != null) '已读 ${(p.fraction! * 100).round()}%',
            ].join(' · '),
            progress: p.fraction,
            highlighted: true,
          ),
        );
      }
    } else {
      for (final b in books.where((b) => b.status == BookStatus.reading)) {
        final p = _books.progress(b.id);
        if (p.count == 0) continue;
        final entry = _entries.where((e) => e.id == b.id).firstOrNull;
        if (entry != null) {
          spotlights.add(
            ActiveSpotlight(
              entry: entry,
              badge: '正在读',
              subtitle: [
                if (b.author.isNotEmpty) b.author,
                if (p.fraction != null) '已读 ${(p.fraction! * 100).round()}%',
              ].join(' · '),
              progress: p.fraction,
              highlighted: true,
            ),
          );
          break;
        }
      }
    }
    for (final entry in _entries) {
      if (entry.medium == Medium.screen &&
          _screenDetails[entry.id]?.status == WatchStatus.watching) {
        final info = _screenDetails[entry.id]!;
        spotlights.add(
          ActiveSpotlight(
            entry: entry,
            badge: '正在看',
            subtitle: info.caption,
            progress: info.kind == ScreenKind.tv && info.total > 0
                ? info.seen / info.total
                : null,
          ),
        );
        break;
      }
    }
    for (final entry in _entries) {
      if (entry.medium == Medium.game &&
          _gameRuns[entry.id]?.status == PlayStatus.playing) {
        final run = _gameRuns[entry.id]!;
        spotlights.add(
          ActiveSpotlight(
            entry: entry,
            badge: '正在玩',
            subtitle: run.caption,
          ),
        );
        break;
      }
    }
    return spotlights;
  }

  @override
  Widget build(BuildContext context) {
    if (widget._isWidgetShelf) {
      return ArchiveCovers(
        lookup: _cover,
        revision: _revision,
        child: Scaffold(
          appBar: AppBar(
            actions: [
              IconButton(
                tooltip: '添加书籍',
                icon: const Icon(Icons.add),
                onPressed: () => _edit(context, null, Medium.book),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: BookShelf(
              store: _books,
              mobile: _mobile,
              revision: _revision,
              onChange: _refresh,
            ),
          ),
        ),
      );
    }
    final shelf = _filter == Medium.book
        ? BookShelf(
            store: _books,
            searchFocus: _bookSearchFocus,
            mobile: _mobile,
            revision: _revision,
            onChange: _refresh,
          )
        : _filter == Medium.game
        ? PosterShelf(
            medium: Medium.game,
            entries: _entries,
            mobile: _mobile,
            onEdit: _edit,
            statuses: [for (final s in PlayStatus.values) s.label],
            status: (id) => _gameRuns[id]?.status?.label,
            caption: (id) => _gameRuns[id]?.caption ?? '',
          )
        : _filter == Medium.screen
        ? ScreenShelf(
            entries: _entries,
            details: _screenDetails,
            mobile: _mobile,
            onEdit: _edit,
          )
        : null;
    final spotlights = _filter == null ? _activeSpotlights() : const <ActiveSpotlight>[];
    return BookOverlayHost(
      store: _books,
      onChange: _refresh,
      child: ArchiveCovers(
        lookup: _cover,
        revision: _revision,
        child: _mobile
            ? MobileLibrary(
                shelf: shelf,
                spotlights: spotlights,
                entries: _entries,
                filter: _filter,
                onFilter: _select,
                onSettings: _openSettings,
                onEdit: _edit,
              )
            : Scaffold(
                body: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) => DesktopLibrary(
                      shelf: shelf,
                      spotlights: spotlights,
                      onFindBook:
                          _filter != Medium.book ||
                              _entries.every((e) => e.medium != Medium.book)
                          ? null
                          : () => _bookSearchFocus.requestFocus(),
                      entries: _entries,
                      filter: _filter,
                      onFilter: _select,
                      onSettings: _openSettings,
                      onEdit: _edit,
                      expanded: constraints.maxWidth >= 1024,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
