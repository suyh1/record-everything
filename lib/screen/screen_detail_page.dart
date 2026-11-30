import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../archive_style.dart';
import '../entry_editor.dart';
import '../library.dart';
import 'episode_panel.dart';
import 'guide_data.dart';
import 'guide_lookup.dart';
import 'poster_lookup.dart';
import 'screen_store.dart';

class ScreenDetailPage extends StatefulWidget {
  const ScreenDetailPage({
    super.key,
    required this.entry,
    required this.store,
    required this.posters,
    required this.mobile,
  });
  final Entry entry;
  final ScreenStore store;
  final PosterLookup posters;
  final bool mobile;
  @override
  State<ScreenDetailPage> createState() => _ScreenDetailPageState();
}

class _ScreenDetailPageState extends State<ScreenDetailPage> {
  late Entry entry;
  late ScreenInfo info;
  ScreenGuide? guide;
  Uint8List? poster;
  late final lookup = GuideLookup(widget.posters);
  late final TextEditingController query;
  List<PosterMatch> candidates = [];
  String? message;
  bool busy = false;
  bool matching = false;
  int generation = 0;
  int revision = 0;
  int ratingGeneration = 0;
  Object? ratingQuery;
  String ratingStatus = '暂未匹配';

  @override
  void initState() {
    super.initState();
    entry = widget.entry;
    _read();
    query = TextEditingController(text: _searchTitle(entry.title));
    _loadDouban();
    if (guide == null) _loadInitial();
  }

  String _searchTitle(String title) =>
      title.replaceFirst(RegExp(r'\s*第[一二三四五六七八九十百零\d]+季\s*$'), '').trim();
  void _read() {
    entry = widget.store.work(entry.id) ?? entry;
    info = widget.store.catalog(id: entry.id)[entry.id] ?? const ScreenInfo();
    guide = widget.store.guide(entry.id);
    poster = widget.store.poster(entry.id);
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void _loadInitial() {
    if (info.tmdbId != null && info.kind != null) {
      _fetch(info.kind!, info.tmdbId!);
    } else {
      _search(auto: true);
    }
  }

  Future<void> _loadDouban({bool refresh = false}) async {
    final subjectId = info.doubanId;
    final data = guide;
    final kind = info.kind;
    // TMDB groups seasons together. Keep the season when the local record names one.
    final useLocalTitle =
        data == null ||
        (doubanSeason(entry.title).isNotEmpty &&
            _searchTitle(entry.title) == data.title);
    final title = useLocalTitle ? entry.title : data.title;
    final facts = data?.facts;
    final date = facts?['上映日期'] ?? facts?['首播日期'] ?? facts?['首播年份'] ?? '';
    final guideYear = RegExp(r'\b(?:18|19|20)\d{2}\b').stringMatch(date);
    final year = useLocalTitle && info.year.isNotEmpty
        ? info.year
        : guideYear ?? info.year;
    final key = subjectId ?? (info.tmdbId, title, year, kind);
    if (!refresh && ratingQuery == key) return;
    ratingQuery = key;
    final ticket = ++ratingGeneration;
    if (!refresh && info.doubanScore != null) return;
    if (subjectId == null && (kind == null || year.isEmpty)) {
      setState(() => ratingStatus = '暂未匹配');
      return;
    }
    setState(() => ratingStatus = '读取中…');
    try {
      final id =
          subjectId ?? await widget.posters.matchDouban(title, year, kind!);
      if (!mounted || ticket != ratingGeneration) return;
      if (id == null) {
        setState(() => ratingStatus = '暂未匹配');
        return;
      }
      final rating = await widget.posters.doubanRating(id);
      if (!mounted || ticket != ratingGeneration) return;
      widget.store.saveDoubanRating(entry.id, id, rating.score, rating.season);
      setState(() {
        info = widget.store.catalog(id: entry.id)[entry.id]!;
        ratingQuery = id;
        ratingStatus = '暂无评分';
      });
    } catch (_) {
      if (mounted && ticket == ratingGeneration) {
        setState(() => ratingStatus = '暂时无法获取');
      }
    }
  }

  Future<void> _search({bool auto = false}) async {
    final term = query.text.trim();
    final ticket = ++generation;
    setState(() {
      matching = true;
      busy = term.isNotEmpty;
      candidates = [];
      message = term.isEmpty ? '请输入电影或剧集名称。' : null;
    });
    if (term.isEmpty) return;
    try {
      final rows = await widget.posters.search(PosterSource.tmdb, term);
      if (!mounted || ticket != generation) return;
      final found = rows.where((m) => m.tmdbId != null).toList();
      final exact = found
          .where(
            (m) =>
                m.title.toLowerCase() == term.toLowerCase() &&
                (info.kind == null || m.kind == info.kind) &&
                info.year.isNotEmpty &&
                m.year == info.year,
          )
          .toList();
      if (auto && exact.length == 1) {
        await _fetch(exact.single.kind, exact.single.tmdbId!);
        return;
      }
      setState(() {
        candidates = found;
        message = found.isEmpty ? '没有找到作品，可尝试原片名。' : '请选择对应的作品。';
      });
    } catch (e) {
      if (mounted && ticket == generation) {
        setState(
          () => message = e is TmdbAccessDenied
              ? 'TMDB 令牌无效，可在首页「设置 → TMDB 影视资料」中更新。'
              : '无法搜索 TMDB，请检查网络后重试。',
        );
      }
    } finally {
      if (mounted && ticket == generation) setState(() => busy = false);
    }
  }

  Future<void> _fetch(
    ScreenKind kind,
    int tmdbId, {
    bool rematched = false,
  }) async {
    final ticket = ++generation;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final data = await lookup.details(kind, tmdbId);
      if (!mounted || ticket != generation) return;
      widget.store.saveGuide(
        entry.id,
        kind,
        tmdbId,
        data,
        rematched: rematched,
      );
      setState(() {
        _read();
        matching = false;
        candidates = [];
        revision++;
      });
      _loadDouban();
    } catch (e) {
      if (mounted && ticket == generation) {
        setState(
          () => message = e is TmdbAccessDenied
              ? 'TMDB 令牌无效，可在首页「设置 → TMDB 影视资料」中更新。'
              : '作品资料暂时无法更新，请重试。',
        );
      }
    } finally {
      if (mounted && ticket == generation) setState(() => busy = false);
    }
  }

  Future<void> _choose(PosterMatch m) async {
    if (info.tmdbId != null &&
        (m.tmdbId != info.tmdbId || m.kind != info.kind)) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('更换关联作品？'),
          content: const Text('原作品的分集观看进度将清除，片名、海报和备注会保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('更换'),
            ),
          ],
        ),
      );
      if (!mounted || yes != true) return;
    }
    final different =
        info.tmdbId == null &&
        (_searchTitle(entry.title).toLowerCase() != m.title.toLowerCase() ||
            (info.year.isNotEmpty && info.year != m.year) ||
            (info.kind != null && info.kind != m.kind));
    await _fetch(m.kind, m.tmdbId!, rematched: different);
  }

  Future<void> _edit(BuildContext anchor) async {
    final interrupted = busy;
    generation++;
    ratingGeneration++;
    ratingQuery = null;
    if (interrupted) setState(() => busy = false);
    final changed = await showEntryEditor(
      context: context,
      anchor: anchor,
      library: widget.store.library,
      screens: widget.store,
      posters: widget.posters,
      screenInfo: info,
      entry: entry,
      medium: Medium.screen,
      mobile: widget.mobile,
    );
    if (!mounted) return;
    if (changed == null) {
      _loadDouban();
      if (interrupted && guide == null) _loadInitial();
      return;
    }
    if (widget.store.work(entry.id) == null) {
      Navigator.pop(context);
      return;
    }
    generation++;
    setState(() {
      _read();
      busy = false;
      message = null;
      matching = false;
      query.text = _searchTitle(entry.title);
    });
    _loadDouban();
    if (guide == null) _loadInitial();
  }

  void _status(WatchStatus status) {
    try {
      widget.store.setStatus(entry.id, status);
      _progressChanged();
    } catch (_) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('观看状态保存失败，请重试。')));
    }
  }

  void _progressChanged() => setState(
    () => info = widget.store.catalog(id: entry.id)[entry.id] ?? info,
  );

  Future<List<CastMember>> _castDirectory() async {
    if (guide!.fullCast) return guide!.cast;
    final cached = widget.store.cast(entry.id);
    if (cached != null) return cached;
    final kind = info.kind!;
    final tmdbId = info.tmdbId!;
    final actors = await lookup.cast(kind, tmdbId);
    if (mounted && actors.isNotEmpty) {
      widget.store.saveCast(entry.id, kind, tmdbId, actors);
    }
    return actors.isEmpty ? guide!.cast : actors;
  }

  Widget _identity() {
    final facts = guide?.facts ?? {};
    final score = info.doubanScore;
    final douban = info.doubanSeason.isEmpty
        ? '豆瓣'
        : '豆瓣（${info.doubanSeason}）';
    final meta = [
      if (info.year.isNotEmpty) info.year,
      if (info.kind != null) info.kind!.label,
      if (facts['类型'] != null) facts['类型']!,
      if (facts['片长'] != null) facts['片长']!,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.title,
          style: TextStyle(
            fontSize: widget.mobile ? 30 : 36,
            height: 1.16,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.9,
          ),
        ),
        if (facts['原名'] != null && facts['原名'] != entry.title)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              facts['原名']!,
              style: const TextStyle(fontSize: 17, color: archiveMuted),
            ),
          ),
        if (meta.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(meta.join('  ·  ')),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: archiveAccent,
              fontSize: widget.mobile ? 16 : 14,
              fontWeight: FontWeight.w700,
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                if (facts['TMDB 评分'] != null) Text('TMDB  ${facts['TMDB 评分']}'),
                if (score != null)
                  Text('$douban  ${score.toStringAsFixed(1)} / 10')
                else if (ratingStatus == '暂时无法获取')
                  TextButton(
                    onPressed: () => _loadDouban(refresh: true),
                    child: const Text('重试豆瓣评分'),
                  )
                else
                  Text(
                    '$douban  $ratingStatus',
                    style: const TextStyle(
                      color: archiveMuted,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if ((facts['导演'] ?? facts['主创']) != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              facts['导演'] != null ? '导演　${facts['导演']}' : '主创　${facts['主创']}',
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          children: [
            for (final status in WatchStatus.values)
              ChoiceChip(
                label: Text(status.label),
                selected: info.status == status,
                onSelected: (_) => _status(status),
              ),
          ],
        ),
        if (entry.note.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('我的观影笔记', style: TextStyle(fontWeight: FontWeight.w700)),
          Text(entry.note),
        ],
      ],
    );
  }

  Widget _hero({required bool landscape}) {
    final local = poster;
    final cover = local == null
        ? const MediaArtwork(medium: Medium.screen)
        : Image.memory(local, fit: BoxFit.contain);
    final url = guide?.backdrop ?? '';
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: AspectRatio(
        aspectRatio: landscape ? (widget.mobile ? 2.25 : 3) : 2 / 3,
        child: ColoredBox(
          color: const Color(0xff252525),
          child: landscape && url.isNotEmpty
              ? Image.network(
                  url,
                  fit: BoxFit.cover,
                  frameBuilder: (_, child, frame, _) =>
                      frame == null ? cover : child,
                  errorBuilder: (_, _, _) => cover,
                )
              : cover,
        ),
      ),
    );
  }

  Widget _matching() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '匹配影视资料',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            if (guide != null)
              TextButton(
                onPressed: () {
                  generation++;
                  setState(() {
                    busy = false;
                    matching = false;
                    message = null;
                  });
                },
                child: const Text('取消'),
              ),
          ],
        ),
        TextField(
          controller: query,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            labelText: '片名或原名',
            suffixIcon: IconButton(
              tooltip: '搜索资料',
              onPressed: () => _search(),
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(message!),
          ),
        for (final m in candidates)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(m.title),
            subtitle: Text(
              [
                m.year,
                m.kind.label,
                'TMDB',
              ].where((s) => s.isNotEmpty).join('  ·  '),
            ),
            onTap: busy ? null : () => _choose(m),
            trailing: const Icon(Icons.chevron_right),
          ),
      ],
    );
  }

  Widget _content() {
    final data = guide;
    final doubanScore = info.doubanScore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('正在载入 TMDB 资料…'),
          ),
        if (matching)
          _matching()
        else if (message != null)
          Row(
            children: [
              Expanded(child: Text(message!)),
              TextButton(
                onPressed: busy ? null : _loadInitial,
                child: const Text('重试'),
              ),
            ],
          ),
        if (data != null) ...[
          if (info.kind == ScreenKind.tv && data.seasons.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: EpisodePanel(
                key: ValueKey((info.tmdbId, revision)),
                store: widget.store,
                lookup: lookup,
                id: entry.id,
                tmdbId: info.tmdbId!,
                guide: data,
                changed: _progressChanged,
                mobile: widget.mobile,
              ),
            )
          else if (info.kind == ScreenKind.tv) ...[
            const _SectionHeading('追剧进度'),
            const Text('资料来源尚未公布季目录。'),
            const SizedBox(height: 22),
          ],
          const _SectionHeading('剧情简介'),
          Text(
            data.overview.isEmpty ? '资料来源尚未提供简介。' : data.overview,
            style: const TextStyle(fontSize: 16, height: 1.6),
          ),
          const SizedBox(height: 22),
          const _SectionHeading('演员与角色'),
          if (data.cast.isEmpty)
            const Text('资料来源尚未提供演员名单。')
          else
            _Cast(cast: data.cast, load: _castDirectory),
          const SizedBox(height: 22),
          const _SectionHeading('作品资料'),
          for (final field in {
            ...data.facts,
            if (doubanScore != null)
              '豆瓣评分': [
                '${doubanScore.toStringAsFixed(1)} / 10',
                if (info.doubanSeason.isNotEmpty) info.doubanSeason,
              ].join(' · '),
          }.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 85,
                    child: Text(
                      field.key,
                      style: const TextStyle(color: archiveMuted),
                    ),
                  ),
                  Expanded(child: SelectableText(field.value)),
                ],
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                doubanScore == null ? '资料来源　TMDB' : '资料来源　TMDB、豆瓣',
                style: const TextStyle(color: archiveMuted),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        _loadDouban(refresh: true);
                        _loadInitial();
                      },
                child: const Text('更新资料'),
              ),
              TextButton(
                onPressed: busy ? null : () => _search(),
                child: const Text('重新匹配'),
              ),
            ],
          ),
        ] else if (!matching && !busy)
          TextButton(onPressed: () => _search(), child: const Text('匹配影视资料')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        info.kind == ScreenKind.tv
            ? '剧集详情'
            : info.kind == ScreenKind.movie
            ? '电影详情'
            : '影视详情',
      ),
      actions: [
        Builder(
          builder: (anchor) => IconButton(
            tooltip: '编辑观影记录',
            onPressed: () => _edit(anchor),
            icon: const Icon(Icons.edit_outlined),
          ),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide =
              !widget.mobile &&
              box.maxWidth >= 820 &&
              MediaQuery.textScalerOf(context).scale(16) < 26;
          if (wide) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: box.maxWidth >= 1080 ? 320 : 250,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(26, 12, 20, 32),
                        children: [
                          _hero(landscape: false),
                          const SizedBox(height: 18),
                          _identity(),
                        ],
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(26, 12, 32, 40),
                        children: [
                          if (guide?.backdrop.isNotEmpty == true) ...[
                            _hero(landscape: true),
                            const SizedBox(height: 22),
                          ],
                          _content(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(
              widget.mobile ? 16 : 24,
              8,
              widget.mobile ? 16 : 24,
              32,
            ),
            children: [
              _hero(landscape: true),
              const SizedBox(height: 14),
              _identity(),
              const SizedBox(height: 22),
              _content(),
            ],
          );
        },
      ),
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _Cast extends StatelessWidget {
  const _Cast({required this.cast, required this.load});
  final List<CastMember> cast;
  final Future<List<CastMember>> Function() load;
  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 120 + scale * 77,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cast.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final actor = cast[i];
              const fallback = ColoredBox(
                color: archiveLine,
                child: Center(
                  child: Icon(Icons.person_outline, color: archiveMuted),
                ),
              );
              return SizedBox(
                width: 100,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 100,
                      height: 115,
                      child: actor.photo.isEmpty
                          ? fallback
                          : Image.network(
                              actor.photo,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                              frameBuilder: (_, child, frame, _) =>
                                  frame == null ? fallback : child,
                              errorBuilder: (_, _, _) => fallback,
                            ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      actor.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (actor.role.isNotEmpty)
                      Text(
                        actor.role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: archiveMuted,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        TextButton(
          onPressed: () {
            var request = load();
            showDialog<void>(
              context: context,
              builder: (c) => StatefulBuilder(
                builder: (_, update) => AlertDialog(
                  title: const Text('演员与角色'),
                  content: SizedBox(
                    width: 420,
                    height: 480,
                    child: FutureBuilder<List<CastMember>>(
                      future: request,
                      builder: (_, snapshot) {
                        final actors = snapshot.data ?? cast;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (snapshot.connectionState ==
                                ConnectionState.waiting)
                              const Text('正在载入演员名单…')
                            else if (snapshot.hasError)
                              TextButton(
                                onPressed: () => update(() => request = load()),
                                child: const Text('更多演员暂时无法载入，重试'),
                              )
                            else
                              Text(
                                '共 ${actors.length} 位演员',
                                style: const TextStyle(color: archiveMuted),
                              ),
                            Expanded(
                              child: ListView.builder(
                                itemCount: actors.length,
                                itemBuilder: (_, i) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(actors[i].name),
                                  subtitle: Text(actors[i].role),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
            );
          },
          child: const Text('查看演员名单'),
        ),
      ],
    );
  }
}
