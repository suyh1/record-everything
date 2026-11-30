import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../archive_motion.dart';
import '../archive_style.dart';
import '../library.dart';
import 'game_lookup.dart';

Future<GameSubject?> pickGame(
  BuildContext context,
  GameLookup lookup,
  String initial, {
  required bool mobile,
}) {
  final picker = GamePicker(lookup: lookup, initial: initial);
  final reduced = MediaQuery.disableAnimationsOf(context);
  if (!mobile) {
    return showDialog<GameSubject>(
      context: context,
      animationStyle: reduced ? AnimationStyle.noAnimation : null,
      builder: (_) =>
          Dialog(child: SizedBox(width: 560, height: 620, child: picker)),
    );
  }
  final page = Scaffold(body: SafeArea(child: picker));
  return Navigator.of(context).push<GameSubject>(
    reduced
        ? PageRouteBuilder(
            pageBuilder: (_, _, _) => page,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
          )
        : MaterialPageRoute(fullscreenDialog: true, builder: (_) => page),
  );
}

class GamePicker extends StatefulWidget {
  const GamePicker({super.key, required this.lookup, required this.initial});
  final GameLookup lookup;
  final String initial;
  @override
  State<GamePicker> createState() => _GamePickerState();
}

class _GamePickerState extends State<GamePicker> {
  late final _query = TextEditingController(text: widget.initial);
  final _thumbCache = <Uri, Future<Uint8List>>{};
  List<GameSubject> _results = [];

  Future<Uint8List> _loadThumb(Uri uri) => _thumbCache.putIfAbsent(
    uri,
    () => widget.lookup.thumbnail(uri).onError((Object e, StackTrace s) {
      _thumbCache.remove(uri);
      Error.throwWithStackTrace(e, s);
    }),
  );
  GameSubject? _preview;
  String? _message;
  bool _busy = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initial.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _clear() {
    _generation++;
    _busy = false;
    _results = [];
    _message = null;
    _preview = null;
  }

  Future<void> _search({int? id}) async {
    final term = _query.text.trim();
    if (term.isEmpty && id == null) return;
    FocusScope.of(context).unfocus();
    final generation = ++_generation;
    setState(() {
      _message = null;
      _preview = null;
      if (id == null) _results = [];
      _busy = true;
    });
    try {
      final link = id ?? bangumiLinkId(term);
      if (link == null &&
          RegExp(r'^https?://', caseSensitive: false).hasMatch(term)) {
        throw const FormatException('请粘贴 Bangumi 的游戏条目链接。');
      }
      final preview = link == null ? null : await widget.lookup.detail(link);
      final results = link == null ? await widget.lookup.search(term) : null;
      if (!mounted || generation != _generation) return;
      setState(() {
        _preview = preview;
        if (results != null) _results = results;
        if (results?.isEmpty == true) _message = '没有找到游戏，可尝试原名或粘贴条目链接。';
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _message = e is FormatException
              ? e.message
              : '暂时无法读取 Bangumi。可重试、粘贴条目链接或返回手动录入。';
        });
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final controls = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '查找游戏',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: '关闭查找',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: TextField(
          controller: _query,
          autofocus: widget.initial.isEmpty,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(_clear),
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            labelText: '游戏名或 Bangumi 条目链接',
            suffixIcon: IconButton(
              tooltip: '搜索',
              onPressed: _busy ? null : () => _search(),
              icon: const Icon(Icons.search),
            ),
          ),
        ),
      ),
      if (_busy) const LinearProgressIndicator(),
    ];
    final results = <Widget>[
      if (_message != null) Semantics(liveRegion: true, child: Text(_message!)),
      if (preview != null) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _GameThumb(
              key: ValueKey(preview.thumb),
              load: _loadThumb,
              uri: preview.thumb,
              width: posterPreviewSize.width,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    preview.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (preview.caption.isNotEmpty)
                    Text(
                      preview.caption,
                      style: const TextStyle(color: archiveMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (preview.summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(preview.summary),
          ),
      ] else if (_busy && _results.isEmpty)
        for (var i = 0; i < 4; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                ArchiveSkeleton(width: 37, height: 56, radius: 2),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ArchiveSkeleton(width: 180, height: 16),
                      SizedBox(height: 8),
                      ArchiveSkeleton(width: 120, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          )
      else
        for (final match in _results)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
            leading: _GameThumb(
              key: ValueKey(match.thumb),
              load: _loadThumb,
              uri: match.thumb,
              width: 37,
            ),
            title: Text(match.title),
            subtitle: match.caption.isEmpty
                ? null
                : Text(
                    match.caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : () => _search(id: match.id),
          ),
    ];
    final actions = preview == null
        ? null
        : Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              children: [
                if (_results.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _preview = null),
                    child: const Text('返回结果'),
                  ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, preview),
                  child: const Text('使用这款游戏'),
                ),
              ],
            ),
          );
    const inset = EdgeInsets.symmetric(horizontal: 18, vertical: 8);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < MediaQuery.textScalerOf(context).scale(240)) {
          return ListView(
            children: [
              ...controls,
              Padding(
                padding: inset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: results,
                ),
              ),
              ?actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...controls,
            Expanded(
              child: ListView(padding: inset, children: results),
            ),
            ?actions,
          ],
        );
      },
    );
  }
}

class _GameThumb extends StatefulWidget {
  const _GameThumb({
    super.key,
    required this.load,
    required this.uri,
    required this.width,
  });
  final Future<Uint8List> Function(Uri) load;
  final Uri? uri;
  final double width;
  @override
  State<_GameThumb> createState() => _GameThumbState();
}

class _GameThumbState extends State<_GameThumb> {
  late final Future<Uint8List>? bytes = widget.uri == null
      ? null
      : widget.load(widget.uri!);
  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.width * 1.5,
    child: ColoredBox(
      color: Medium.game.tint,
      child: FutureBuilder<Uint8List>(
        future: bytes,
        builder: (_, snap) {
          const fallback = Icon(
            Icons.sports_esports_outlined,
            color: archiveMuted,
          );
          return snap.hasData
              ? Image.memory(
                  snap.data!,
                  fit: BoxFit.contain,
                  cacheWidth: 160,
                  errorBuilder: (_, _, _) => fallback,
                )
              : fallback;
        },
      ),
    ),
  );
}
