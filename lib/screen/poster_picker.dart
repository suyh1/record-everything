import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'poster_lookup.dart';

typedef SelectedPoster = ({PosterMatch match, Uint8List bytes});

Future<SelectedPoster?> showPosterPicker(
  BuildContext context, {
  required PosterLookup lookup,
  required String initial,
  required bool mobile,
}) {
  Widget picker() =>
      PosterPicker(lookup: lookup, initial: initial, mobile: mobile);
  final reduced =
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);
  if (mobile && reduced) {
    return Navigator.of(context).push(
      PageRouteBuilder<SelectedPoster>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => Scaffold(body: SafeArea(child: picker())),
      ),
    );
  }
  return mobile
      ? Navigator.of(context).push(
          MaterialPageRoute<SelectedPoster>(
            fullscreenDialog: true,
            builder: (_) => Scaffold(body: SafeArea(child: picker())),
          ),
        )
      : showDialog<SelectedPoster>(
          context: context,
          animationStyle: reduced ? AnimationStyle.noAnimation : null,
          builder: (_) =>
              Dialog(child: SizedBox(width: 540, height: 610, child: picker())),
        );
}

class PosterPicker extends StatefulWidget {
  const PosterPicker({
    super.key,
    required this.lookup,
    required this.initial,
    required this.mobile,
  });
  final PosterLookup lookup;
  final String initial;
  final bool mobile;
  @override
  State<PosterPicker> createState() => _PosterPickerState();
}

class _PosterPickerState extends State<PosterPicker> {
  late final _query = TextEditingController(text: widget.initial);
  Timer? _debounce;
  int _generation = 0;
  int _pending = 0;
  final _matches = <PosterMatch>[];
  final _failed = <String>[];
  PosterMatch? _selecting;
  String? _imageError;

  @override
  void initState() {
    super.initState();
    _changed(widget.initial, immediate: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _changed(String input, {bool immediate = false}) {
    final generation = ++_generation;
    final term = input.trim();
    _debounce?.cancel();
    setState(() {
      _matches.clear();
      _failed.clear();
      _imageError = null;
      _selecting = null;
      _pending = term.isEmpty ? 0 : PosterSource.values.length;
    });
    if (term.isEmpty) return;
    void search() {
      for (final source in PosterSource.values) {
        _load(source, term, generation);
      }
    }

    if (immediate) {
      search();
    } else {
      _debounce = Timer(const Duration(milliseconds: 240), search);
    }
  }

  Future<void> _load(PosterSource source, String query, int generation) async {
    try {
      final matches = await widget.lookup.search(source, query);
      if (mounted && generation == _generation) {
        setState(() => _matches.addAll(matches));
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(
          () => _failed.add(
            e is TmdbAccessDenied
                ? 'TMDB 拒绝了此令牌，可在「海报来源」中更新或清除。'
                : '${source.label}暂时无法访问。',
          ),
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _pending--);
    }
  }

  Future<void> _select(PosterMatch match) async {
    if (_selecting != null) return;
    final generation = _generation;
    setState(() {
      _selecting = match;
      _imageError = null;
    });
    try {
      final bytes = await widget.lookup.download(match);
      if (mounted &&
          generation == _generation &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, (match: match, bytes: bytes));
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _selecting = null;
          _imageError = '这张海报下载失败，可点按重试或选择其他版本。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final term = _query.text.trim();
    final message =
        _imageError ?? (_failed.isNotEmpty ? _failed.join(' ') : null);
    return Padding(
      padding: EdgeInsets.all(widget.mobile ? 16 : 24),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '查找海报',
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '海报来源',
                      onPressed: _selecting != null
                          ? null
                          : () async {
                              final changed = await showDialog<bool>(
                                context: context,
                                builder: (_) =>
                                    _SourceSettings(lookup: widget.lookup),
                              );
                              if (mounted && changed == true) {
                                _changed(_query.text, immediate: true);
                              }
                            },
                      icon: const Icon(Icons.tune),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _query,
                  autofocus: term.isEmpty || !widget.mobile,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: '电影或剧集名称',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: _changed,
                  onSubmitted: (value) => _changed(value, immediate: true),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 2,
                  child: _pending == 0
                      ? const Divider(height: 1)
                      : const LinearProgressIndicator(semanticsLabel: '正在搜索海报'),
                ),
                if (message != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          message,
                          style: const TextStyle(color: archiveMuted),
                        ),
                      ),
                      if (_failed.isNotEmpty)
                        TextButton(
                          onPressed: () => _changed(term, immediate: true),
                          child: const Text('重试'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (_matches.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  term.isEmpty
                      ? '输入片名，搜索豆瓣和 TMDB 海报。'
                      : _pending > 0
                      ? '正在查找…'
                      : _failed.length == PosterSource.values.length
                      ? '可返回手动记录，或选择本地海报。'
                      : '没有找到海报，试试原片名。',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: archiveMuted),
                ),
              ),
            )
          else
            SliverList.separated(
              itemCount: _matches.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final match = _matches[index];
                return ListTile(
                  key: ValueKey(match.thumb),
                  enabled: _selecting == null,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 5,
                  ),
                  leading: SizedBox(
                    width: 40,
                    height: 60,
                    child: ColoredBox(
                      color: archiveLine,
                      child: FutureBuilder<Uint8List>(
                        future: widget.lookup.thumbnail(match),
                        builder: (_, snapshot) {
                          final bytes = snapshot.data;
                          if (bytes == null) {
                            return snapshot.hasError
                                ? const Icon(Icons.image_outlined)
                                : const SizedBox.expand();
                          }
                          return Image.memory(
                            bytes,
                            fit: BoxFit.cover,
                            cacheWidth: 100,
                            excludeFromSemantics: true,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.image_outlined),
                          );
                        },
                      ),
                    ),
                  ),
                  title: Text(match.title),
                  subtitle: Text(
                    [
                      if (match.year.isNotEmpty) match.year,
                      match.kind.label,
                      match.source.label,
                    ].join('  ·  '),
                  ),
                  trailing: _selecting == match
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 20,
                        ),
                  onTap: () => _select(match),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _SourceSettings extends StatefulWidget {
  const _SourceSettings({required this.lookup});
  final PosterLookup lookup;
  @override
  State<_SourceSettings> createState() => _SourceSettingsState();
}

class _SourceSettingsState extends State<_SourceSettings> {
  late final _token = TextEditingController(text: widget.lookup.token);
  late bool _remember = widget.lookup.remembered;
  String? _error;
  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  void _save() {
    try {
      widget.lookup.configure(_token.text, remember: _remember);
      Navigator.pop(context, true);
    } catch (_) {
      setState(() => _error = '设置保存失败，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('海报来源'),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '默认同时搜索豆瓣与 TMDB 公开页面。在 TMDB 账号的「设置 → API」中可取得只读访问令牌，填写后改用官方搜索 API。',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'API Read Access Token',
              helperText: '留空使用公开搜索',
            ),
          ),
          CheckboxListTile(
            value: _remember,
            onChanged: (v) => setState(() => _remember = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('在此设备记住令牌'),
            subtitle: const Text('勾选后以明文保存在本机资料库。'),
          ),
          if (_error != null) Text(_error!),
          const Divider(),
          const SizedBox(height: 8),
          Image.asset('assets/art/tmdb.png', width: 96, semanticLabel: 'TMDB'),
          const SizedBox(height: 6),
          const Text(
            'This product uses the TMDB API but is not endorsed or certified by TMDB.',
            style: TextStyle(fontSize: 12, color: archiveMuted),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('应用')),
    ],
  );
}
