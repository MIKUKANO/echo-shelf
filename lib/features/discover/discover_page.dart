import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/source_manifest.dart';
import '../../core/source/audio_source_provider.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/archive_wave_shelf.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../book_detail/book_detail_page.dart';
import '../player/book_play_button.dart';
import '../downloads/downloads_page.dart';
import '../sources/source_config_sheet.dart';
import 'discovery_books.dart';
import 'discovery_controls.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage(
      {super.key,
      required this.controller,
      this.active = true,
      this.library,
      this.onGoToSources});
  final AppController controller;
  final bool active;
  final ({String sourceId, String feedId})? library;
  final VoidCallback? onGoToSources;
  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

enum _View { covers, wave, list }

class _DiscoverPageState extends State<DiscoverPage> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  SourceManifest? _source;
  bool _searching = false, _loading = false, _login = false;
  _View? _preference;
  _View get _view =>
      _preference ?? (_category == null ? _View.wave : _View.covers);
  String? _error;
  String _query = '';
  List<Audiobook> _books = const [];
  int _request = 0;
  List<DiscoveryFeed> _categories = const [], _rankings = const [];
  DiscoveryFeed? _ranking, _category;
  int _accountVersion = 0;
  bool get _personal => widget.library != null;
  bool _hasLatest = true, _hasSearch = true;
  String _period = '';
  final _scroll = ScrollController();

  void _configure(SourceManifest? source) {
    final provider =
        source == null ? null : widget.controller.providerFor(source.id);
    final api = provider is DiscoveryProvider ? provider : null;
    _rankings = api?.rankings ?? const [];
    _categories = api?.categories ?? const [];
    _hasLatest = api?.hasLatest ?? true;
    _hasSearch = api?.hasSearch ?? true;
    _ranking = _hasLatest ? null : _rankings.firstOrNull;
    _period = _ranking?.initialPeriod ?? '';
    _category =
        !_hasLatest && _ranking == null ? _categories.firstOrNull : null;
    if (_personal) {
      _category = api is AccountLibraryProvider
          ? api.accountFeeds
              .where((feed) => feed.id == widget.library!.feedId)
              .firstOrNull
          : null;
      _ranking = null;
      _hasSearch = false;
    }
    _query = '';
    _searching = false;
    _search.clear();
    _books = const [];
    _source = source;
    _loading = _login = false;
    _error = null;
    _request++;
  }

  void _selectChart(DiscoveryFeed? rank, [String? period]) {
    if (_category == null &&
        rank == _ranking &&
        (period == null || period == _period)) {
      return;
    }
    _category = null;
    _ranking = rank;
    _period = period ??
        (rank != null && rank.periods.containsKey(_period)
            ? _period
            : rank?.initialPeriod ?? '');
    _reloadFromTop();
  }

  void _selectCategory(DiscoveryFeed? feed) {
    if (_category == feed) return;
    _category = feed;
    _reloadFromTop();
  }

  void _reloadFromTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(DiscoverPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
    if (widget.active != oldWidget.active ||
        oldWidget.controller != widget.controller) {
      _sync();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _search.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _sync() {
    if (!widget.active) return;
    final sources = widget.controller.installedSources;
    final next = _personal
        ? sources
            .where((source) => source.id == widget.library!.sourceId)
            .firstOrNull
        : sources.isEmpty
            ? null
            : sources.firstWhere((s) => s.id == _source?.id,
                orElse: () => sources.first);
    if (next != _source) {
      setState(() => _configure(next));
      if (next != null) _load();
    } else if (next != null &&
        _personal &&
        _accountVersion != widget.controller.accountVersion(next.id)) {
      _accountVersion = widget.controller.accountVersion(next.id);
      _books = const [];
      _load();
    } else if (_login &&
        next != null &&
        widget.controller.isSourceConfigured(next) &&
        _error == null) {
      _load();
    }
  }

  Future<void> _load() async {
    final source = _source;
    if (source == null || (_personal && _category == null)) return;
    final request = ++_request;
    _accountVersion = widget.controller.accountVersion(source.id);
    final feed = _category ?? _ranking;
    final action = _query.isNotEmpty || (feed?.query.isNotEmpty ?? false)
        ? source.rules?.search
        : feed == null
            ? source.rules?.latest
            : feed.action;
    final needsLogin = action?.requiresAuth == true &&
        source.auth.fields.isNotEmpty &&
        !widget.controller.isSourceConfigured(source);
    setState(() {
      _error = null;
      _login = needsLogin;
      _loading = !needsLogin;
    });
    if (needsLogin) return;
    try {
      final provider = widget.controller.providerFor(source.id);
      if (provider == null) throw StateError('请在「音源」中刷新仓库并更新音源');
      final List<Audiobook> books;
      if (_query.isNotEmpty) {
        books = await provider.search(_query);
      } else if (provider is DiscoveryProvider && feed != null) {
        books = await provider.browseFeed(feed,
            period: _category == null ? _period : null);
      } else {
        books = await provider.browseLatest();
      }
      if (!mounted || request != _request) return;
      setState(() {
        _books = books;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = e is StateError ? e.message : '加载失败';
        _login = e is SourceAuthExpiredException;
        _loading = false;
      });
    }
  }

  void _submit(String text) {
    _focus.unfocus();
    _query = text.trim();
    _reloadFromTop();
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (_searching) {
      _focus.requestFocus();
    } else {
      _focus.unfocus();
      _search.clear();
      if (_query.isNotEmpty) _submit('');
    }
  }

  void _open(Audiobook book) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              BookDetailPage(book: book, controller: widget.controller)));

  Future<void> _filters() async {
    final sources = widget.controller.installedSources;
    await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
                child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
                    children: [
                  const ArchiveSectionHeader(title: '音源'),
                  for (final source in sources)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(source.name),
                        trailing: source == _source
                            ? const Icon(CupertinoIcons.check_mark, size: 19)
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          if (_source == source) return;
                          setState(() => _configure(source));
                          _reloadFromTop();
                        }),
                  const SizedBox(height: 14),
                  const ArchiveSectionHeader(title: '显示方式'),
                  const SizedBox(height: 10),
                  GlassSegmentedControl<_View>(
                      segments: const [
                        GlassSegment(value: _View.covers, label: '封面'),
                        GlassSegment(value: _View.wave, label: '立体书架'),
                        GlassSegment(value: _View.list, label: '列表')
                      ],
                      selected: _view,
                      onChanged: (value) {
                        Navigator.pop(ctx);
                        setState(() => _preference = value);
                      }),
                ])));
  }

  Widget _browseHeader(SourceManifest source) {
    final category = _category;
    if (_personal) {
      return ArchiveSectionHeader(
          title: category?.title ?? '音源书房',
          trailing: _books.isNotEmpty && !_loading && !_login && _error == null
              ? TextButton.icon(
                  onPressed: _addPersonalToBookshelf,
                  icon: const Icon(CupertinoIcons.bookmark, size: 14),
                  label: const Text('加入书架'))
              : null);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_query.isNotEmpty)
        ArchiveSectionHeader(title: '搜索结果', trailing: _count())
      else ...[
        DiscoveryShortcuts(
            categories: _categories,
            rankings: category == null ? const [] : _rankings,
            selected: category ?? _ranking,
            onCategory: _selectCategory,
            onRanking: _selectChart,
            onFilter: _filters),
        if (category != null)
          ArchiveSectionHeader(
              title: category.title,
              trailing: _hasLatest || _ranking != null
                  ? TextButton.icon(
                      onPressed: () => _selectCategory(null),
                      icon: const Icon(CupertinoIcons.xmark, size: 14),
                      label: const Text('退出分类'))
                  : _count())
        else if (_rankings.isNotEmpty)
          DiscoveryTabs(
              rankings: _rankings,
              showLatest: _hasLatest,
              active: _ranking,
              period: _period,
              onSelect: _selectChart,
              onPeriod: (value) => _selectChart(_ranking, value))
        else if (_hasLatest)
          ArchiveSectionHeader(
              title: source.type == 'rss' ? '订阅节目' : '最近更新',
              trailing: _count()),
      ],
    ]);
  }

  Widget? _count() => _books.isEmpty || _loading || _login || _error != null
      ? null
      : Text('${_books.length} 本',
          style: Theme.of(context).textTheme.bodySmall);

  Widget _playButton(Audiobook book, bool inList) =>
      BookPlayButton(controller: widget.controller, book: book, inList: inList);

  Future<void> _addPersonalToBookshelf() async {
    final count = await widget.controller.addBooksToBookshelf(_books);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(count == 0 ? '这些书已在书架中' : '已加入书架 $count 本')));
  }

  void _openDownloads() => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DownloadsPage(controller: widget.controller)));

  Widget _offlineLink() => ListenableBuilder(
      listenable: widget.controller.downloads,
      builder: (context, _) => widget.controller.downloads.allRecords.isEmpty
          ? const SizedBox.shrink()
          : TextButton.icon(
              onPressed: _openDownloads,
              icon: const Icon(CupertinoIcons.arrow_down_circle, size: 18),
              label: const Text('听已缓存的书')));

  Widget _body(SourceManifest? source) {
    if (_personal && (source == null || _category == null)) {
      return const Center(child: Text('此音源或栏目已不可用'));
    }
    if (source == null) {
      return Padding(
          padding: const EdgeInsets.only(top: 96),
          child: Column(children: [
            const ArchiveShelfEmptyArt(size: 90),
            const SizedBox(height: 16),
            Text('添加音源，开始找书', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 20),
            GlassPillButton(
                label: '安装音源',
                icon: CupertinoIcons.plus,
                onTap: widget.onGoToSources),
            _offlineLink(),
          ]));
    }
    if (_loading) {
      return Padding(
          padding: const EdgeInsets.only(top: 112),
          child: Column(children: [
            const CupertinoActivityIndicator(),
            const SizedBox(height: 14),
            _offlineLink()
          ]));
    }
    if (_error != null || _login) {
      return Padding(
          padding: const EdgeInsets.only(top: 112),
          child: Column(children: [
            Text(_login ? '登录${source.name}后可查看此内容' : _error!,
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(spacing: 12, children: [
              if (_login)
                GlassPillButton(
                    label: '登录',
                    icon: CupertinoIcons.person_crop_circle,
                    onTap: () async {
                      final request = _request;
                      final saved = await showSourceConfigSheet(
                          context, widget.controller, source);
                      if (saved && mounted && request == _request) _load();
                    }),
              if (_error != null) GlassPillButton(label: '重试', onTap: _load),
            ]),
            _offlineLink(),
          ]));
    }
    if (_books.isEmpty) {
      if (_hasSearch &&
          !_hasLatest &&
          _query.isEmpty &&
          _ranking == null &&
          _category == null) {
        return const Padding(
            padding: EdgeInsets.only(top: 64),
            child: Center(child: Text('输入书名，搜索这个音源里的书')));
      }
      return Padding(
          padding: const EdgeInsets.only(top: 64),
          child: Center(
              child: Text(_query.isNotEmpty
                  ? '没找到相关书籍，试试其他关键词'
                  : _category != null
                      ? (_personal ? '暂无书籍' : '此分类暂无书籍')
                      : '暂无内容')));
    }
    return ArchiveWaveShelf(
        key: ValueKey((source.id, _query, _ranking, _period, _category)),
        books: _books,
        hasRankBar: _rankings.isNotEmpty || _categories.isNotEmpty,
        onOpen: _open);
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    final hasBooks =
        _books.isNotEmpty && !_loading && !_login && _error == null;
    final ranked = _query.isEmpty && _category == null && _ranking != null;
    final showShelf = _view == _View.wave && hasBooks && _query.isEmpty;
    final covers = _view == _View.covers && _query.isEmpty;
    final inset = ((MediaQuery.sizeOf(context).width - 680) / 2)
        .clamp(20.0, double.infinity);
    return RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverAppBar(
                  floating: true,
                  snap: true,
                  toolbarHeight: 62,
                  centerTitle: false,
                  backgroundColor: ArchiveDesign.appBarBackground(context),
                  surfaceTintColor: Colors.transparent,
                  title: _personal
                      ? Text(source?.name ?? '音源书房')
                      : _searching && source != null
                          ? TextField(
                              controller: _search,
                              focusNode: _focus,
                              onSubmitted: _submit,
                              textInputAction: TextInputAction.search,
                              decoration: InputDecoration(
                                  border: InputBorder.none,
                                  hintText: '搜索书名',
                                  suffixIcon: IconButton(
                                      tooltip: '搜索',
                                      onPressed: () => _submit(_search.text),
                                      icon: const Icon(CupertinoIcons.search,
                                          size: 19))))
                          : InkWell(
                              onTap: source == null ? null : _filters,
                              borderRadius: BorderRadius.circular(8),
                              child: ArchiveMasthead(
                                  title: '听屿',
                                  brand: true,
                                  code: source?.name)),
                  actions: [
                    if (_searching)
                      GlassIconChip(
                          tooltip: '关闭搜索',
                          icon: CupertinoIcons.xmark,
                          onTap: _toggleSearch),
                    if (!_searching && source != null && _hasSearch)
                      GlassIconChip(
                          tooltip: '搜索',
                          icon: CupertinoIcons.search,
                          onTap: _toggleSearch),
                    if (!_searching)
                      GlassIconChip(
                          tooltip: '离线缓存',
                          icon: CupertinoIcons.arrow_down_circle,
                          onTap: _openDownloads),
                    if (source != null && (_searching || _query.isNotEmpty))
                      GlassIconChip(
                          tooltip: '筛选',
                          icon: CupertinoIcons.line_horizontal_3_decrease,
                          onTap: _filters),
                    const SizedBox(width: 12)
                  ]),
              if (source != null)
                SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
                    sliver: SliverToBoxAdapter(child: _browseHeader(source))),
              if (!hasBooks || showShelf)
                SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 8, inset, 0),
                    sliver: SliverToBoxAdapter(child: _body(source))),
              if (showShelf)
                ArchiveListLink(inset: inset, count: _books.length),
              if (hasBooks)
                SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
                    sliver: covers
                        ? DiscoveryBooks(
                            books: _books,
                            ranked: ranked,
                            coverAction: _playButton,
                            onOpen: _open)
                        : SliverList.builder(
                            itemCount: _books.length,
                            itemBuilder: (context, index) {
                              final book = _books[index];
                              return BookCoverListTile(
                                  trailing: _playButton(book, true),
                                  book: book,
                                  onTap: () => _open(book),
                                  leading:
                                      ranked ? RankNumber(index + 1) : null);
                            })),
              const SliverToBoxAdapter(child: SizedBox(height: 186)),
            ]));
  }
}
