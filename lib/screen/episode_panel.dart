import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import 'guide_data.dart';
import 'guide_lookup.dart';
import 'screen_store.dart';

class EpisodePanel extends StatefulWidget {
  const EpisodePanel({
    super.key,
    required this.store,
    required this.lookup,
    required this.id,
    required this.tmdbId,
    required this.guide,
    required this.changed,
    required this.mobile,
  });
  final ScreenStore store;
  final GuideLookup lookup;
  final int id, tmdbId;
  final ScreenGuide guide;
  final VoidCallback changed;
  final bool mobile;
  @override
  State<EpisodePanel> createState() => _EpisodePanelState();
}

class _EpisodePanelState extends State<EpisodePanel> {
  late int _season;
  List<EpisodeGuide>? _episodes;
  String? _error;
  bool _loading = false;
  int _generation = 0;
  List<SeasonGuide> get seasons {
    final seenNumbers = <int>{};
    return [
      for (final s in widget.guide.seasons)
        if (seenNumbers.add(s.number)) s,
    ];
  }

  late ScreenInfo _info;
  late Set<int> _seen;

  void _syncProgress() {
    _info = widget.store.catalog(id: widget.id)[widget.id] ?? const ScreenInfo();
    _seen = widget.store.seenEpisodes(widget.id, _season);
  }

  @override
  void initState() {
    super.initState();
    final regular = seasons.where((s) => s.number > 0);
    _season =
        (regular
                    .where(
                      (s) =>
                          widget.store
                              .seenEpisodes(widget.id, s.number)
                              .length <
                          s.count,
                    )
                    .firstOrNull ??
                regular.firstOrNull ??
                seasons.first)
            .number;
    _syncProgress();
    _load(_season);
  }

  @override
  void didUpdateWidget(EpisodePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guide != widget.guide || oldWidget.id != widget.id) {
      if (!seasons.any((s) => s.number == _season) && seasons.isNotEmpty) {
        _season = seasons.first.number;
      }
      _syncProgress();
    }
  }

  Future<void> _load(int number, {bool refresh = false}) async {
    final generation = ++_generation;
    final cached = widget.store.episodes(widget.id, number);
    setState(() {
      _season = number;
      _syncProgress();
      _episodes = cached;
      _loading =
          cached == null ||
          refresh ||
          cached.length != seasons.firstWhere((s) => s.number == number).count;
      _error = null;
    });
    if (!_loading) return;
    try {
      final rows = await widget.lookup.episodes(widget.tmdbId, number);
      if (!mounted || generation != _generation) return;
      widget.store.saveEpisodes(widget.id, widget.tmdbId, number, rows);
      setState(() {
        _episodes = rows;
        _syncProgress();
      });
      widget.changed();
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = '这一季的分集暂时无法更新。');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  bool _mark(Iterable<int> numbers, bool watched) {
    try {
      widget.store.markEpisodes(widget.id, _season, numbers, watched: watched);
      setState(_syncProgress);
      widget.changed();
      return true;
    } catch (_) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('进度保存失败，请重试。')));
      return false;
    }
  }

  Future<void> _openSeason() async {
    final number = _season;
    final episodes = _episodes;
    if (episodes == null) return;
    final page = _SeasonPage(
      title: seasons.firstWhere((s) => s.number == number).name,
      season: number,
      episodes: episodes,
      getSeen: () => widget.store.seenEpisodes(widget.id, number),
      onMark: _mark,
      mobile: widget.mobile,
    );
    await Navigator.push(
      context,
      MediaQuery.disableAnimationsOf(context)
          ? PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => page,
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
            )
          : MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final watched = _seen;
    final next = _episodes
        ?.where((e) => !watched.contains(e.number))
        .firstOrNull;
    final selected = seasons.firstWhere((s) => s.number == _season);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              '追剧进度',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 23),
            ),
            Text('正片已看 ${info.seen} / ${info.total} 集'),
          ],
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: info.total == 0 ? 0 : (info.seen / info.total).clamp(0, 1),
          minHeight: 4,
          semanticsLabel: '正片观看进度',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButton<int>(
                isExpanded: true,
                value: _season,
                items: [
                  for (final s in seasons)
                    DropdownMenuItem(
                      value: s.number,
                      child: Text(
                        s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) _load(v);
                },
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${watched.length} / ${_episodes?.length ?? selected.count} 集',
            ),
            IconButton(
              tooltip: '更新本季分集',
              onPressed: _loading ? null : () => _load(_season, refresh: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_loading) const Text('正在载入分集…'),
        if (_error != null)
          TextButton(
            onPressed: () => _load(_season, refresh: true),
            child: Text('$_error 重试'),
          ),
        if (_episodes != null) ...[
          if (next != null)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                icon: const Icon(Icons.check),
                label: Text('标记第 ${next.number} 集已看'),
                onPressed: () => _mark([next.number], true),
              ),
            ),
          if (_episodes!.isEmpty) const Text('本季尚未公布分集。'),
          for (final e in _episodes!.take(3))
            _EpisodeRow(
              episode: e,
              watched: watched.contains(e.number),
              toggle: () => _mark([e.number], !watched.contains(e.number)),
              open: () => showEpisode(context, e, _season),
            ),
          if (_episodes!.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _openSeason,
                icon: const Icon(Icons.view_list_outlined),
                label: Text('查看全季 ${_episodes!.length} 集'),
              ),
            ),
        ],
      ],
    );
  }
}

class _SeasonPage extends StatefulWidget {
  const _SeasonPage({
    required this.title,
    required this.season,
    required this.episodes,
    required this.getSeen,
    required this.onMark,
    required this.mobile,
  });
  final String title;
  final int season;
  final List<EpisodeGuide> episodes;
  final Set<int> Function() getSeen;
  final bool Function(Iterable<int>, bool) onMark;
  final bool mobile;
  @override
  State<_SeasonPage> createState() => _SeasonPageState();
}

class _SeasonPageState extends State<_SeasonPage> {
  @override
  Widget build(BuildContext context) {
    final seen = widget.getSeen();
    final all = widget.episodes.every((e) => seen.contains(e.number));
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView.builder(
              padding: EdgeInsets.symmetric(
                horizontal: widget.mobile ? 16 : 32,
                vertical: 16,
              ),
              itemCount: widget.episodes.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '已看 ${seen.length} / ${widget.episodes.length} 集',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: Text(all ? '清除本季观看进度？' : '将本季全部标为已看？'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('确定'),
                                ),
                              ],
                            ),
                          );
                          if (mounted &&
                              ok == true &&
                              widget.onMark(
                                widget.episodes.map((e) => e.number),
                                !all,
                              )) {
                            setState(() {});
                          }
                        },
                        child: Text(all ? '清除本季进度' : '整季看过'),
                      ),
                    ],
                  );
                }
                final e = widget.episodes[i - 1];
                return _EpisodeRow(
                  episode: e,
                  watched: seen.contains(e.number),
                  open: () => showEpisode(context, e, widget.season),
                  toggle: () {
                    if (widget.onMark([e.number], !seen.contains(e.number))) {
                      setState(() {});
                    }
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    required this.watched,
    required this.open,
    required this.toggle,
  });
  final EpisodeGuide episode;
  final bool watched;
  final VoidCallback open, toggle;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: IconButton(
      tooltip: '${watched ? '取消' : '标记'}第 ${episode.number} 集已看',
      onPressed: toggle,
      icon: Icon(
        watched ? Icons.check_circle : Icons.radio_button_unchecked,
        color: watched
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
    title: Text(
      '第 ${episode.number} 集　${episode.title}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      [episode.date, episode.runtime].where((s) => s.isNotEmpty).join('　'),
    ),
    onTap: open,
    trailing: const Icon(Icons.chevron_right),
  );
}

Future<void> showEpisode(BuildContext context, EpisodeGuide e, int? season) =>
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(e.title.isEmpty ? '第 ${e.number} 集' : e.title),
        content: SizedBox(
          width: 470,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                [
                  if (season != null) '第 $season 季',
                  '第 ${e.number} 集',
                  e.date,
                  e.runtime,
                ].where((s) => s.isNotEmpty).join('　'),
              ),
              if (e.image.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      e.image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: archiveLine,
                        child: Icon(Icons.movie_outlined),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                e.overview.isEmpty ? '该集尚无剧情简介。' : e.overview,
                style: const TextStyle(height: 1.55),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
