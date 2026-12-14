import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/source_manifest.dart';
import '../../core/source/providers/declarative_api_provider.dart';
import '../../core/theme/archive_design.dart';
import '../../core/source/providers/lrts_ranking.dart';
import '../../core/theme/archive_wave_shelf.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../book_detail/book_detail_page.dart';
import '../sources/source_config_sheet.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage(
      {super.key,
      required this.controller,
      this.active = true,
      this.onGoToSources});
  final AppController controller;
  final bool active;
  final VoidCallback? onGoToSources;
  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  SourceManifest? _source;
  bool _searching = false, _list = false, _loading = false, _login = false;
  String? _error;
  String _query = '';
  List<Audiobook> _books = const [];
  int _request = 0;
  LrtsRanking _ranking = LrtsRanking.hot;
  int _period = 3;

  void _selectRank(LrtsRanking rank, int period) {
    if (rank == _ranking && period == _period) return;
    _ranking = rank;
    _period = period;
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
    super.dispose();
  }

  void _sync() {
    if (!widget.active) return;
    final sources = widget.controller.installedSources;
    final next = sources.isEmpty
        ? null
        : sources.firstWhere((s) => s.id == _source?.id,
            orElse: () => sources.first);
    if (next != _source) {
      _request++;
      setState(() {
        if (next == null) {
          _searching = false;
          _query = '';
          _search.clear();
        }
        if (next?.id != _source?.id) {
          _ranking = LrtsRanking.hot;
          _period = 3;
        }
        _source = next;
        _books = const [];
        _error = null;
        _loading = false;
        _login = false;
      });
      if (next != null) _load();
    } else if (_login &&
        next != null &&
        widget.controller.isSourceConfigured(next) &&
        _error == null) {
      _load();
    }
  }

  Future<void> _load() async {
    final source = _source;
    if (source == null) return;
    final request = ++_request;
    final action = _query.isEmpty ? source.rules?.latest : source.rules?.search;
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
      if (provider == null) throw StateError('暂不支持此音源');
      final List<Audiobook> books;
      if (_query.isNotEmpty) {
        books = await provider.search(_query);
      } else if (provider is DeclarativeApiSourceProvider &&
          LrtsRanking.supports(source)) {
        books = await provider.browseRanking(_ranking, _period);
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
    _load();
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
                  const ArchiveSectionHeader(title: '音源', code: '01 / SOURCE'),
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
                          setState(() {
                            _source = source;
                            _ranking = LrtsRanking.hot;
                            _period = 3;
                            _books = const [];
                          });
                          _load();
                        }),
                  const SizedBox(height: 14),
                  const ArchiveSectionHeader(title: '显示方式', code: '02 / VIEW'),
                  const SizedBox(height: 10),
                  GlassSegmentedControl<bool>(
                      segments: const [
                        GlassSegment(value: false, label: '立体书架'),
                        GlassSegment(value: true, label: '列表')
                      ],
                      selected: _list,
                      onChanged: (value) {
                        Navigator.pop(ctx);
                        setState(() => _list = value);
                      }),
                ])));
  }

  Widget _rankBar() {
    final color = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GlassSegmentedControl<LrtsRanking>(segments: [
        for (final rank in LrtsRanking.values)
          GlassSegment(value: rank, label: rank.title)
      ], selected: _ranking, onChanged: (rank) => _selectRank(rank, _period)),
      if (_ranking != LrtsRanking.newest)
        Wrap(spacing: 4, children: [
          for (final item in LrtsRanking.periods.entries)
            Semantics(
                selected: item.key == _period,
                child: TextButton(
                  onPressed: () => _selectRank(_ranking, item.key),
                  style: TextButton.styleFrom(
                      foregroundColor: item.key == _period
                          ? color.primary
                          : color.onSurfaceVariant),
                  child: Text(item.value,
                      style: TextStyle(
                          fontWeight: item.key == _period
                              ? FontWeight.bold
                              : FontWeight.normal,
                          decoration: item.key == _period
                              ? TextDecoration.underline
                              : null)),
                )),
        ]),
    ]);
  }

  Widget _body(SourceManifest? source) {
    if (source == null) {
      return Padding(
          padding: const EdgeInsets.only(top: 96),
          child: Column(children: [
            const ArchiveShelfEmptyArt(size: 90),
            const SizedBox(height: 20),
            GlassPillButton(
                label: '安装音源',
                icon: CupertinoIcons.plus,
                onTap: widget.onGoToSources),
          ]));
    }
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.only(top: 145),
          child: Center(child: CupertinoActivityIndicator()));
    }
    if (_error != null || _login) {
      return Padding(
          padding: const EdgeInsets.only(top: 112),
          child: Column(children: [
            if (!_login) Text(_error!),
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
          ]));
    }
    if (_books.isEmpty) {
      return const Padding(
          padding: EdgeInsets.only(top: 120),
          child: Center(child: Text('暂无内容')));
    }
    return ArchiveWaveShelf(
        key: ValueKey((source.id, _query, _ranking, _period)),
        books: _books,
        hasRankBar: _query.isEmpty && LrtsRanking.supports(source),
        onOpen: _open);
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    final hasBooks =
        _books.isNotEmpty && !_loading && !_login && _error == null;
    final ranked = _query.isEmpty && LrtsRanking.supports(source);
    final showShelf = !_list && hasBooks;
    final compact = ranked && MediaQuery.sizeOf(context).height < 740;
    final filter = GlassIconChip(
        tooltip: '筛选',
        icon: CupertinoIcons.line_horizontal_3_decrease,
        onTap: _filters);
    return RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverAppBar(
                  floating: true,
                  snap: true,
                  toolbarHeight: 56,
                  backgroundColor: ArchiveDesign.appBarBackground(context),
                  surfaceTintColor: Colors.transparent,
                  title: _searching && source != null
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
                      : ArchiveMasthead(
                          title: '听屿',
                          code:
                              compact ? source!.name : 'TINGYU / AUDIO ARCHIVE',
                          brand: true),
                  actions: [
                    if (compact) filter,
                    if (source != null)
                      GlassIconChip(
                          tooltip: _searching ? '关闭搜索' : '搜索',
                          icon: _searching
                              ? CupertinoIcons.xmark
                              : CupertinoIcons.search,
                          onTap: _toggleSearch),
                    const SizedBox(width: 24)
                  ]),
              if (!compact)
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    sliver: SliverToBoxAdapter(
                        child: ArchiveSectionHeader(
                            title: _query.isNotEmpty
                                ? '搜索结果'
                                : source?.name ?? '发现',
                            code: '01 / CATALOG',
                            trailing: source == null ? null : filter))),
              if (ranked)
                SliverPadding(
                    padding: EdgeInsets.fromLTRB(24, compact ? 2 : 12, 24, 0),
                    sliver: SliverToBoxAdapter(child: _rankBar())),
              if (!hasBooks || showShelf)
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    sliver: SliverToBoxAdapter(child: _body(source))),
              if (showShelf)
                const SliverPadding(
                    padding: EdgeInsets.fromLTRB(24, 28, 24, 0),
                    sliver: SliverToBoxAdapter(
                        child: ArchiveSectionHeader(
                            title: '全部书籍', code: '02 / INDEX'))),
              if (hasBooks)
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                    sliver: SliverList.builder(
                        itemCount: _books.length,
                        itemBuilder: (context, index) {
                          final book = _books[index];
                          return BookCoverListTile(
                              book: book,
                              onTap: () => _open(book),
                              trailing: ranked
                                  ? Text((index + 1).toString().padLeft(2, '0'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge)
                                  : const Icon(CupertinoIcons.arrow_up_right,
                                      size: 18));
                        })),
              const SliverToBoxAdapter(child: SizedBox(height: 186)),
            ]));
  }
}
