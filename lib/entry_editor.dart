import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import 'archive_style.dart';
import 'books/book_cover.dart' show chooseBookCover;
import 'games/game_editor_fields.dart';
import 'games/game_lookup.dart';
import 'games/game_store.dart';
import 'library.dart';
import 'screen/poster_lookup.dart';
import 'screen/poster_picker.dart';
import 'screen/screen_store.dart';

Future<int?> showEntryEditor({
  required BuildContext context,
  required BuildContext anchor,
  required Library library,
  required ScreenStore screens,
  required PosterLookup posters,
  required ScreenInfo screenInfo,
  required Medium medium,
  required bool mobile,
  Entry? entry,
  GameStore? games,
  GameLookup gameLookup = const GameLookup(),
  GameRun? gameRun,
  bool findGameOnOpen = false,
}) {
  final navigator = Navigator.of(context);
  final box = anchor.findRenderObject();
  final overlay = navigator.overlay?.context.findRenderObject();
  Rect? source() {
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        overlay == null ||
        !overlay.attached) {
      return null;
    }
    return MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      Offset.zero & box.size,
    );
  }

  final reduced =
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);
  return navigator.push<int>(
    RawDialogRoute<int>(
      settings: RouteSettings(
        name: entry == null ? 'work/new' : 'work/${entry.id}',
      ),
      anchorPoint: source()?.center,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: archiveInk.withValues(alpha: mobile ? .26 : .17),
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 310),
      transitionBuilder: (_, _, _, child) => child,
      pageBuilder: (_, animation, _) => EntryEditor(
        library: library,
        screens: screens,
        posters: posters,
        screenInfo: screenInfo,
        games: games,
        gameLookup: gameLookup,
        gameRun: gameRun,
        findGameOnOpen: findGameOnOpen,
        medium: medium,
        entry: entry,
        mobile: mobile,
        animation: animation,
        source: source,
      ),
    ),
  );
}

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    super.key,
    required this.library,
    required this.screens,
    required this.posters,
    required this.screenInfo,
    required this.medium,
    required this.mobile,
    required this.animation,
    required this.source,
    this.entry,
    this.games,
    this.gameLookup = const GameLookup(),
    this.gameRun,
    this.findGameOnOpen = false,
  });

  final Library library;
  final GameStore? games;
  final GameLookup gameLookup;
  final GameRun? gameRun;
  final bool findGameOnOpen;
  final ScreenStore screens;
  final PosterLookup posters;
  final ScreenInfo screenInfo;
  final Medium medium;
  final bool mobile;
  final Animation<double> animation;
  final Rect? Function() source;
  final Entry? entry;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor>
    with SingleTickerProviderStateMixin {
  static const stops = [.35, .65, 1.0];
  late final extent = AnimationController.unbounded(
    vsync: this,
    value: stops[1],
  );
  late final title = TextEditingController(text: widget.entry?.title);
  late final note = TextEditingController(text: widget.entry?.note);
  final titleFocus = FocusNode();
  final noteFocus = FocusNode();
  final formKey = GlobalKey();
  final saveErrorKey = GlobalKey();
  late Medium medium = widget.medium;
  Rect? lastSource;
  bool invalidTitle = false;
  bool closing = false;
  String? saveError;
  late ScreenKind? kind = widget.screenInfo.kind;
  late WatchStatus? watchStatus =
      widget.screenInfo.status ??
      (widget.entry == null ? WatchStatus.planned : null);
  late String year = widget.screenInfo.year;
  late String posterSource = widget.screenInfo.source;
  late int? tmdbId = widget.screenInfo.tmdbId;
  late int? doubanId = widget.screenInfo.doubanId;
  late Uint8List? poster = widget.entry?.medium == Medium.screen
      ? widget.screens.poster(widget.entry!.id)
      : null;
  late final games = widget.games ?? GameStore(widget.library);
  GameDraft? _gameDraft;
  final gameFields = GlobalKey<GameEditorFieldsState>();
  bool loadingGame = false;
  GameDraft get gameDraft {
    final id = widget.entry?.medium == Medium.game ? widget.entry?.id : null;
    return _gameDraft ??= GameDraft(
      id == null
          ? (subject: null, cover: null, localCover: false)
          : games.detail(id),
      widget.gameRun ??
          (id == null
              ? const GameRun(status: PlayStatus.planned)
              : games.runs(id).firstOrNull ?? const GameRun()),
    );
  }

  bool loadingPoster = false;
  String? posterError;

  bool get reduced =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);
  String get heading {
    if (medium == Medium.screen) return widget.entry == null ? '添加影视' : '观影记录';
    if (medium == Medium.book) return widget.entry == null ? '添加作品' : '编辑作品';
    if (widget.entry == null) return '添加游戏';
    final run = widget.gameRun;
    if (run == null) return '编辑游戏记录';
    return run.number == null ? '记录新周目' : '编辑第 ${run.number} 周目';
  }

  @override
  void dispose() {
    _gameDraft?.dispose();
    extent.dispose();
    title.dispose();
    note.dispose();
    titleFocus.dispose();
    noteFocus.dispose();
    super.dispose();
  }

  void close([int? result]) {
    if (closing || ModalRoute.of(context)?.isCurrent != true) return;
    closing = true;
    Navigator.pop(context, result);
  }

  void save() {
    if (closing ||
        loadingGame ||
        loadingPoster ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (title.text.trim().isEmpty) {
      setState(() => invalidTitle = true);
      titleFocus.requestFocus();
      return;
    }
    try {
      late final int savedId;
      if (medium == Medium.screen) {
        savedId = widget.screens.save(
          title.text,
          note.text,
          ScreenInfo(
            kind: kind,
            status: watchStatus,
            year: year,
            source: posterSource,
            tmdbId: tmdbId,
            doubanId: doubanId,
          ),
          poster,
          id: widget.entry?.id,
        );
      } else if (medium == Medium.game) {
        if (gameFields.currentState?.validate() != true) return;
        savedId = games.save(
          title.text,
          note.text,
          gameDraft.detail,
          gameDraft.run,
          id: widget.entry?.id,
        );
      } else {
        widget.library.save(
          medium,
          title.text,
          note.text,
          id: widget.entry?.id,
        );
        savedId = widget.entry?.id ?? widget.library.db.lastInsertRowId;
      }
      close(savedId);
    } on SqliteException {
      setState(() => saveError = '保存失败，请检查可用空间后重试。');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final errorContext = saveErrorKey.currentContext;
        if (errorContext != null) Scrollable.ensureVisible(errorContext);
      });
    }
  }

  void snapTo(double target, [double velocity = 0]) {
    if (reduced) {
      extent.value = target;
    } else {
      extent.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 320, damping: 35),
          extent.value,
          target,
          velocity,
          snapToEnd: true,
        ),
      );
    }
  }

  void settle(double velocity) {
    if (extent.value < .29 || (extent.value < .40 && velocity < -1)) {
      close();
      return;
    }
    final predicted = extent.value + .18 * velocity;
    final target = stops.reduce(
      (a, b) => (a - predicted).abs() < (b - predicted).abs() ? a : b,
    );
    snapTo(target, velocity);
  }

  Widget grip(double travel) {
    void increase() => snapTo(extent.value < .64 ? stops[1] : stops.last);
    void decrease() => snapTo(extent.value > .66 ? stops[1] : stops.first);
    return Semantics(
      label: '调整面板高度',
      onIncrease: increase,
      onDecrease: decrease,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => extent.value > .9 ? decrease() : increase(),
        onVerticalDragStart: (_) => extent.stop(),
        onVerticalDragUpdate: (details) {
          final delta = -details.delta.dy / math.max(1.0, travel);
          final resisted = extent.value < stops.first && delta < 0;
          extent.value = (extent.value + delta * (resisted ? .3 : 1)).clamp(
            .22,
            1,
          );
        },
        onVerticalDragEnd: (details) =>
            settle(-(details.primaryVelocity ?? 0) / math.max(1.0, travel)),
        onVerticalDragCancel: () => settle(0),
        child: SizedBox(
          height: 48,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: archiveMuted.withValues(alpha: .45),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final mobile = widget.mobile;
    final keyboard = mq.viewInsets.bottom > 0;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): save,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final margin = mobile ? 0.0 : 12.0;
          final left = mq.padding.left + margin;
          final top = mq.padding.top + (mobile ? 6 : margin);
          final available = Rect.fromLTWH(
            left,
            top,
            math.max(
              0,
              constraints.maxWidth - left - mq.padding.right - margin,
            ),
            math.max(
              0,
              constraints.maxHeight -
                  top -
                  math.max(
                    mq.viewInsets.bottom,
                    mobile ? 0.0 : mq.padding.bottom,
                  ) -
                  margin,
            ),
          );
          if (available.isEmpty) return const SizedBox.shrink();
          final width = math.min(available.width, mobile ? 600.0 : 448.0);
          final bottomPadding = mobile && !keyboard ? mq.padding.bottom : 0.0;
          final content = buildPanelContent(
            available.height,
            keyboard,
            bottomPadding,
          );
          return AnimatedBuilder(
            animation: Listenable.merge([widget.animation, extent]),
            child: content,
            builder: (context, child) {
              final source = widget.source();
              if (source != null) lastSource = source;
              final height = mobile
                  ? available.height *
                        (keyboard ? 1.0 : extent.value.clamp(.22, 1))
                  : math.min(
                      available.height,
                      (medium == Medium.book ? 430 : 640) +
                          7 * (mq.textScaler.scale(16) - 16),
                    );
              final size = Size(width, height);
              final target = mobile
                  ? Rect.fromLTWH(
                      available.center.dx - width / 2,
                      available.bottom - height,
                      width,
                      height,
                    )
                  : _desktopPosition(available, size, lastSource);
              final t = reduced || source == null
                  ? 1.0
                  : Curves.easeOutCubic.transform(widget.animation.value);
              final rect = Rect.lerp(source ?? target, target, t)!;
              final radius = BorderRadius.lerp(
                BorderRadius.circular(12),
                mobile
                    ? const BorderRadius.vertical(top: Radius.circular(24))
                    : BorderRadius.circular(12),
                t,
              )!;
              return Stack(
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: Material(
                      color: archivePaper,
                      shadowColor: archiveInk.withValues(alpha: .35),
                      elevation: mobile ? 10 : 14,
                      shape: RoundedRectangleBorder(
                        borderRadius: radius,
                        side: const BorderSide(color: archiveLine),
                      ),
                      animationDuration: Duration.zero,
                      clipBehavior: Clip.antiAlias,
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minWidth: width,
                        maxWidth: width,
                        minHeight: height,
                        maxHeight: height,
                        child: Opacity(
                          opacity: reduced
                              ? 1
                              : const Interval(
                                  .18,
                                  .9,
                                ).transform(widget.animation.value),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Rect _desktopPosition(Rect available, Size size, Rect? source) {
    if (source == null) {
      return Rect.fromCenter(
        center: available.center,
        width: size.width,
        height: size.height,
      );
    }
    final below = source.bottom + 8;
    final above = source.top - 8 - size.height;
    final y = below + size.height <= available.bottom || above < available.top
        ? below
        : above;
    final x = source.center.dx < available.center.dx
        ? source.left
        : source.right - size.width;
    return Rect.fromLTWH(
      x.clamp(available.left, math.max(available.left, available.right - size.width)),
      y.clamp(available.top, math.max(available.top, available.bottom - size.height)),
      size.width,
      size.height,
    );
  }

  Widget buildPanelContent(double travel, bool keyboard, double bottomPadding) {
    final mobile = widget.mobile;
    final inset = mobile ? 22.0 : 26.0;
    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        inset,
        mobile && !keyboard ? 0 : 16,
        inset,
        12,
      ),
      child: Row(
        children: [
          Icon(
            widget.entry == null
                ? Icons.note_add_outlined
                : Icons.edit_note_rounded,
            color: archiveAccent,
            size: 19,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              heading,
              style: const TextStyle(
                color: archiveInk,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
    final form = Padding(
      key: formKey,
      padding: EdgeInsets.fromLTRB(inset, 18, inset, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WritingField(
            label: '标题',
            hint: '作品名称',
            controller: title,
            focus: titleFocus,
            headline: true,
            autofocus: !mobile,
            reduced: reduced,
            error: invalidTitle ? '请输入作品标题。' : null,
            action: mobile ? TextInputAction.next : TextInputAction.done,
            onSubmitted: mobile
                ? (_) => noteFocus.requestFocus()
                : (_) => save(),
            onChanged: (text) {
              if (invalidTitle && text.trim().isNotEmpty) {
                setState(() => invalidTitle = false);
              }
            },
          ),
          const SizedBox(height: 20),
          if (medium == Medium.screen) buildPosterControls(),
          if (medium == Medium.game)
            GameEditorFields(
              key: gameFields,
              draft: gameDraft,
              lookup: widget.gameLookup,
              title: title,
              mobile: widget.mobile,
              existing: widget.entry?.medium == Medium.game,
              findOnOpen: widget.findGameOnOpen,
              onBusy: (value) => setState(() {
                loadingGame = value;
                if (title.text.trim().isNotEmpty) invalidTitle = false;
              }),
            ),
          buildMediaSelector(),
          const SizedBox(height: 20),
          _WritingField(
            label: '备注',
            hint: '写下备注…',
            controller: note,
            focus: noteFocus,
            reduced: reduced,
            action: TextInputAction.newline,
          ),
          if (saveError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                key: saveErrorKey,
                liveRegion: true,
                child: Text(
                  saveError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
        ],
      ),
    );
    final footer = buildActions(inset, bottomPadding);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: heading,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final chrome = [
            if (mobile && !keyboard) grip(travel),
            header,
            const Divider(height: 1, color: archiveLine),
          ];
          if (constraints.maxHeight < 222 * scale + bottomPadding) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...chrome, form, footer],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...chrome,
              Expanded(child: SingleChildScrollView(child: form)),
              const Divider(height: 1, color: archiveLine),
              footer,
            ],
          );
        },
      ),
    );
  }

  Widget buildActions(double inset, double bottomPadding) {
    final mobile = widget.mobile;
    final isMac = Theme.of(context).platform == TargetPlatform.macOS;
    final cancel = TextButton(
      onPressed: close,
      style: TextButton.styleFrom(
        foregroundColor: archiveMuted,
        minimumSize: Size(60, mobile ? 48 : 36),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: const Text('取消'),
    );
    final saveButton = FilledButton(
      onPressed: loadingGame || loadingPoster ? null : save,
      style: FilledButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: archiveAccent,
        minimumSize: Size(78, mobile ? 48 : 36),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: const Text('保存'),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        inset,
        mobile ? 10 : 8,
        inset,
        (mobile ? 10 : 8) + bottomPadding,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textWidth = MediaQuery.textScalerOf(context).scale(15) * 2;
          if (constraints.maxWidth < textWidth * 2 + 84) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [saveButton, cancel],
            );
          }
          if (mobile) {
            return Row(
              children: [
                cancel,
                const SizedBox(width: 16),
                Expanded(child: saveButton),
              ],
            );
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              cancel,
              const SizedBox(width: 8),
              Tooltip(
                message: isMac ? '保存 (⌘S)' : '保存 (Ctrl+S)',
                child: saveButton,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> pickPoster({required bool local}) async {
    if (loadingPoster) return;
    setState(() {
      loadingPoster = true;
      posterError = null;
    });
    try {
      if (local) {
        final bytes = await chooseBookCover();
        if (mounted && bytes != null) {
          setState(() {
            poster = bytes;
            posterSource = '本地图片';
          });
        }
      } else {
        final selected = await showPosterPicker(
          context,
          lookup: widget.posters,
          initial: title.text,
          mobile: widget.mobile,
        );
        if (mounted && selected != null) {
          final match = selected.match;
          final sameTitle =
              title.text.trim() == match.title &&
              (year.isEmpty || match.year == year) &&
              kind == match.kind;
          final sameDouban = doubanId == null || doubanId == match.doubanId;
          final sameTmdb = tmdbId == null || tmdbId == match.tmdbId;
          final nextId =
              match.tmdbId ?? (sameTitle && sameDouban ? tmdbId : null);
          if (!await confirmChange(match.kind, nextId) || !mounted) {
            return;
          }
          setState(() {
            doubanId =
                match.doubanId ?? (sameTitle && sameTmdb ? doubanId : null);
            tmdbId = nextId;
            poster = selected.bytes;
            posterSource = match.source.label;
            year = match.year;
            kind = match.kind;
            title.text = match.title;
            invalidTitle = false;
          });
        }
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => posterError = e.message);
    } catch (_) {
      if (mounted) setState(() => posterError = '无法读取图片，请重新选择。');
    } finally {
      if (mounted) setState(() => loadingPoster = false);
    }
  }

  Future<bool> confirmChange(
    ScreenKind? newKind,
    int? newId, {
    bool leavingScreen = false,
  }) async {
    final hasScreenData =
        tmdbId != null ||
        (leavingScreen &&
            (poster != null ||
                doubanId != null ||
                year.isNotEmpty ||
                (widget.entry?.medium == Medium.screen &&
                    watchStatus != null)));
    if (!hasScreenData ||
        (!leavingScreen && kind == newKind && tmdbId == newId)) {
      return true;
    }
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(leavingScreen ? '更改影视的作品类型？' : '更换关联作品？'),
            content: Text(
              leavingScreen
                  ? '保存后会清除海报、观影状态、豆瓣评分及影视资料。'
                  : '保存后会清除原作品的资料和分集观看记录。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(leavingScreen ? '更改类型' : '更换'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Widget buildPosterControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 66,
              height: 99,
              child: ColoredBox(
                color: archiveLine,
                child: poster == null
                    ? const Icon(Icons.movie_outlined, color: archiveMuted)
                    : Image.memory(
                        poster!,
                        fit: BoxFit.cover,
                        cacheWidth: 180,
                        semanticLabel: '已选海报',
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    onPressed: loadingPoster
                        ? null
                        : () => pickPoster(local: false),
                    icon: const Icon(Icons.search),
                    label: const Text('查找海报'),
                  ),
                  TextButton(
                    onPressed: loadingPoster
                        ? null
                        : () => pickPoster(local: true),
                    child: const Text('选择本地图片'),
                  ),
                  if (posterSource.isNotEmpty)
                    Text(
                      [posterSource, if (year.isNotEmpty) year].join('  ·  '),
                      style: const TextStyle(fontSize: 13, color: archiveMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (posterError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                posterError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            DropdownButton<ScreenKind>(
              value: kind,
              hint: const Text('影视类型'),
              items: [
                for (final k in ScreenKind.values)
                  DropdownMenuItem(value: k, child: Text(k.label)),
              ],
              onChanged: (v) async {
                if (v == kind || !await confirmChange(v, null) || !mounted) {
                  return;
                }
                setState(() {
                  kind = v;
                  tmdbId = null;
                  doubanId = null;
                });
              },
            ),
            DropdownButton<WatchStatus>(
              value: watchStatus,
              hint: const Text('观看状态'),
              items: [
                for (final s in WatchStatus.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (v) => setState(() => watchStatus = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget buildMediaSelector() {
    const label = Text(
      '作品类型',
      style: TextStyle(
        color: archiveMuted,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
    final picker = LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth / Medium.values.length <
            2 * MediaQuery.textScalerOf(context).scale(15) + 16;
        final choices = [
          for (final choice in Medium.values)
            Semantics(
              selected: choice == medium,
              child: TextButton(
                onPressed: loadingGame || loadingPoster
                    ? null
                    : () async {
                        if (choice == medium) return;
                        if (widget.entry?.medium == Medium.game &&
                            medium == Medium.game &&
                            games.catalog().containsKey(widget.entry!.id)) {
                          final change = await showDialog<bool>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                              title: const Text('更改游戏的作品类型？'),
                              content: const Text('保存后会移除游戏资料、封面和周目记录。'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(dialog, true),
                                  child: const Text('更改类型'),
                                ),
                              ],
                            ),
                          );
                          if (change != true || !mounted) return;
                        }
                        if (medium == Medium.screen &&
                            !await confirmChange(
                              null,
                              null,
                              leavingScreen: true,
                            )) {
                          return;
                        }
                        if (mounted) setState(() => medium = choice);
                      },
                style: TextButton.styleFrom(
                  minimumSize: Size(48, widget.mobile ? 48 : 36),
                  foregroundColor: choice == medium ? archiveInk : archiveMuted,
                  backgroundColor: stacked && choice == medium
                      ? archiveLine
                      : Colors.transparent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                child: Text(
                  choice.label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: choice == medium
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
            ),
        ];
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: archiveLine),
          ),
          padding: const EdgeInsets.all(2),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: choices,
                )
              : Stack(
                  children: [
                    Positioned.fill(
                      child: ArchiveSelectionTrack(
                        count: Medium.values.length,
                        index: medium.index,
                        color: archiveLine,
                        radius: 5,
                      ),
                    ),
                    Row(
                      children: [
                        for (final choice in choices) Expanded(child: choice),
                      ],
                    ),
                  ],
                ),
        );
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (widget.mobile ||
            constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(15) * 21) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [label, const SizedBox(height: 8), picker],
          );
        }
        return Row(
          children: [
            label,
            const SizedBox(width: 20),
            Expanded(child: picker),
          ],
        );
      },
    );
  }
}

class _WritingField extends StatelessWidget {
  const _WritingField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.focus,
    required this.reduced,
    required this.action,
    this.headline = false,
    this.autofocus = false,
    this.error,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final FocusNode focus;
  final bool reduced;
  final bool headline;
  final bool autofocus;
  final String? error;
  final TextInputAction action;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final speed = reduced ? Duration.zero : const Duration(milliseconds: 180);
    final textStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
      fontSize: headline ? 29 : 16,
      height: headline ? 1.28 : 1.6,
      letterSpacing: headline ? -.6 : 0,
      fontWeight: headline ? FontWeight.w700 : FontWeight.w400,
      color: archiveInk,
    );
    final writing = Semantics(
      label: label,
      child: TextField(
        controller: controller,
        focusNode: focus,
        autofocus: autofocus,
        textInputAction: action,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        minLines: headline ? 1 : 4,
        maxLines: headline ? 1 : null,
        keyboardType: headline ? TextInputType.text : TextInputType.multiline,
        cursorColor: archiveAccent,
        style: textStyle,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          filled: false,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          hintText: hint,
          hintStyle: textStyle?.copyWith(
            color: archiveMuted,
            fontWeight: headline ? FontWeight.w600 : FontWeight.normal,
          ),
          contentPadding: const EdgeInsets.only(top: 4, bottom: 6),
        ),
      ),
    );
    return ListenableBuilder(
      listenable: focus,
      child: writing,
      builder: (context, child) {
        final active = focus.hasFocus || error != null;
        final accent = error == null
            ? archiveAccent
            : Theme.of(context).colorScheme.error;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: GestureDetector(
                onTap: focus.requestFocus,
                behavior: HitTestBehavior.opaque,
                child: AnimatedDefaultTextStyle(
                  duration: speed,
                  curve: Curves.easeOut,
                  style: DefaultTextStyle.of(context).style.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: active ? accent : archiveMuted,
                  ),
                  child: Text(label),
                ),
              ),
            ),
            child!,
            SizedBox(
              height: 2,
              child: Stack(
                alignment: Alignment.bottomLeft,
                children: [
                  const Divider(height: 1, thickness: 1, color: archiveLine),
                  AnimatedFractionallySizedBox(
                    widthFactor: active ? 1 : 0,
                    curve: Curves.easeOutCubic,
                    duration: speed,
                    child: ColoredBox(
                      color: accent,
                      child: const SizedBox(height: 2),
                    ),
                  ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(color: accent, fontSize: 14),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
