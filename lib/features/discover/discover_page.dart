import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/source_manifest.dart';
import '../../core/source/providers/declarative_api_provider.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/archive_wave_shelf.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../book_detail/book_detail_page.dart';
import '../sources/source_config_sheet.dart';

/// Discover page for browsing and searching user-installed remote sources.
class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.controller,
    this.onGoToSources,
  });

  final AppController controller;
  final VoidCallback? onGoToSources;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final TextEditingController _searchController = TextEditingController();
  String? _selectedSourceId;
  List<Audiobook> _results = const [];
  bool _loading = false;
  bool _hasLoadedOnce = false;
  bool _authRequiredError = false;
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFromSelectedSource(SourceManifest manifest) async {
    final provider = widget.controller.providerFor(manifest.id);
    if (provider == null) {
      setState(() {
        _results = const [];
        _loading = false;
        _hasLoadedOnce = true;
        _authRequiredError = false;
        _error = '当前音源暂未支持该类型的解析器。';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _authRequiredError = false;
    });

    try {
      final query = _searchController.text.trim();
      final books = query.isEmpty
          ? await provider.browseLatest()
          : await provider.search(query);
      if (!mounted) return;
      setState(() {
        _results = books;
        _loading = false;
        _hasLoadedOnce = true;
      });
    } on SourceAuthExpiredException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _authRequiredError = true;
        _loading = false;
        _hasLoadedOnce = true;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _authRequiredError = false;
        _loading = false;
        _hasLoadedOnce = true;
      });
    }
  }

  void _openDetail(Audiobook book) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookDetailPage(
          book: book,
          controller: widget.controller,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final sources = widget.controller.installedSources;

        if (sources.isEmpty) {
          return CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                toolbarHeight: 68,
                backgroundColor: ArchiveDesign.appBarBackground(context),
                surfaceTintColor: Colors.transparent,
                title: const ArchiveMasthead(
                  title: '发现',
                  code: 'ARCHIVE · DISCOVER',
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 174),
                sliver: SliverToBoxAdapter(
                  child: ArchivePanel(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          CupertinoIcons.square_stack_3d_up_slash,
                          size: 38,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '尚未安装任何音源',
                          style: AppTypography.sectionTitle(context),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '默认不预装在线音源。请前往「音源」页面同步仓库并按需安装（本地有声书可在「书架」右上角直接导入）。',
                          textAlign: TextAlign.center,
                          style: AppTypography.mutedBody(context),
                        ),
                        const SizedBox(height: 18),
                        GlassPillButton(
                          label: '前往音源页安装',
                          icon: CupertinoIcons.square_stack_3d_up,
                          accent: true,
                          onTap: widget.onGoToSources,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        final selectedManifest = sources.firstWhere(
          (s) => s.id == _selectedSourceId,
          orElse: () => sources.first,
        );
        final needsInitialConfig = selectedManifest.auth.fields.isNotEmpty &&
            selectedManifest.rules?.latest?.requiresAuth == true &&
            !widget.controller.isSourceConfigured(selectedManifest);

        return RefreshIndicator(
          onRefresh: () => _loadFromSelectedSource(selectedManifest),
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                toolbarHeight: 68,
                backgroundColor: ArchiveDesign.appBarBackground(context),
                surfaceTintColor: Colors.transparent,
                title: const ArchiveMasthead(
                  title: '发现',
                  code: 'ARCHIVE · DISCOVER',
                ),
                actions: [
                  GlassIconChip(
                    tooltip: '加载当前音源内容',
                    icon: CupertinoIcons.arrow_clockwise,
                    onTap: _loading
                        ? null
                        : () => _loadFromSelectedSource(selectedManifest),
                  ),
                  const SizedBox(width: 14),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 174),
                sliver: SliverList.list(
                  children: [
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) =>
                          _loadFromSelectedSource(selectedManifest),
                      decoration: InputDecoration(
                        hintText: '搜索「${selectedManifest.name}」有声书或播客…',
                        prefixIcon: const Icon(CupertinoIcons.search, size: 19),
                        suffixIcon: IconButton(
                          tooltip: '搜索',
                          onPressed: () =>
                              _loadFromSelectedSource(selectedManifest),
                          icon: const Icon(CupertinoIcons.arrow_right, size: 18),
                        ),
                        filled: true,
                        fillColor: ArchiveDesign.panelColor(context),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(ArchiveDesign.panelRadius),
                          ),
                          borderSide: BorderSide(
                            color: ArchiveDesign.borderColor(context),
                            width: 0.8,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(ArchiveDesign.panelRadius),
                          ),
                          borderSide: BorderSide(
                            color: colorScheme.primary,
                            width: 1.0,
                          ),
                        ),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(ArchiveDesign.panelRadius),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: sources.map((SourceManifest source) {
                          final selected = source.id == selectedManifest.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _SourceChip(
                              source: source,
                              selected: selected,
                              onTap: () {
                                setState(() {
                                  _selectedSourceId = source.id;
                                  _results = const [];
                                  _error = null;
                                  _authRequiredError = false;
                                  _hasLoadedOnce = false;
                                });
                                _loadFromSelectedSource(source);
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (needsInitialConfig)
                      _ConfigPromptCard(
                        manifest: selectedManifest,
                        title: '「${selectedManifest.name}」需要先配置或登录',
                        onConfigure: () async {
                          final saved = await showSourceConfigSheet(
                            context,
                            widget.controller,
                            selectedManifest,
                          );
                          if (saved) {
                            await _loadFromSelectedSource(selectedManifest);
                          }
                        },
                      )
                    else if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      ArchivePanel(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Text(
                              _authRequiredError
                                  ? '需要登录账号或凭证已过期\n$_error'
                                  : '加载失败\n$_error',
                              textAlign: TextAlign.center,
                              style: AppTypography.mutedBody(context),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              children: [
                                if (_authRequiredError)
                                  GlassPillButton(
                                    label: '去登录 / 配置',
                                    icon: CupertinoIcons.person_crop_circle,
                                    accent: true,
                                    onTap: () async {
                                      final saved = await showSourceConfigSheet(
                                        context,
                                        widget.controller,
                                        selectedManifest,
                                      );
                                      if (saved) {
                                        await _loadFromSelectedSource(
                                          selectedManifest,
                                        );
                                      }
                                    },
                                  ),
                                GlassPillButton(
                                  label: '重试',
                                  onTap: () =>
                                      _loadFromSelectedSource(selectedManifest),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    else if (!_hasLoadedOnce)
                      ArchivePanel(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Text(
                              selectedManifest.description,
                              textAlign: TextAlign.center,
                              style: AppTypography.mutedBody(context),
                            ),
                            const SizedBox(height: 14),
                            GlassPillButton(
                              label: '浏览「${selectedManifest.name}」',
                              icon: CupertinoIcons.compass,
                              accent: true,
                              onTap: () =>
                                  _loadFromSelectedSource(selectedManifest),
                            ),
                          ],
                        ),
                      )
                    else if (_results.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Text(
                            '未找到相关内容，换个关键词或下拉刷新试试。',
                            textAlign: TextAlign.center,
                            style: AppTypography.mutedBody(context),
                          ),
                        ),
                      )
                    else ...[
                      if (_results.length >= 3) ...[
                        ArchiveWaveShelf(
                          books: _results.take(10).toList(),
                          onOpen: _openDetail,
                          sectionCode: selectedManifest.id.toUpperCase(),
                        ),
                        const SizedBox(height: 16),
                        ArchiveSectionHeader(
                          title: '浏览结果 (${_results.length})',
                          code: 'CATALOG',
                        ),
                        const SizedBox(height: 10),
                      ],
                      ..._results.map(
                        (book) => BookCoverListTile(
                          book: book,
                          onTap: () => _openDetail(book),
                          trailing: Icon(
                            CupertinoIcons.chevron_right,
                            size: 17,
                            color: colorScheme.onSurface.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConfigPromptCard extends StatelessWidget {
  const _ConfigPromptCard({
    required this.manifest,
    required this.title,
    required this.onConfigure,
  });

  final SourceManifest manifest;
  final String title;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ArchivePanel(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(CupertinoIcons.slider_horizontal_3, size: 32, color: colorScheme.primary),
          const SizedBox(height: 12),
          Text(
            title,
            style: AppTypography.sectionTitle(context),
          ),
          const SizedBox(height: 6),
          Text(
            manifest.description,
            textAlign: TextAlign.center,
            style: AppTypography.mutedBody(context),
          ),
          const SizedBox(height: 14),
          GlassPillButton(
            label: '立即配置',
            icon: CupertinoIcons.pencil_ellipsis_rectangle,
            accent: true,
            onTap: onConfigure,
          ),
        ],
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final SourceManifest source;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconUrl = source.iconUrl.trim();

    return JellyTapSurface(
      onTap: onTap,
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      enableHaptic: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary.withValues(alpha: isDark ? 0.26 : 0.14)
              : (isDark
                  ? ArchiveDesign.darkSurface
                  : ArchiveDesign.milk.withValues(alpha: 0.92)),
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          border: Border.all(
            color: selected
                ? colorScheme.primary.withValues(alpha: 0.45)
                : ArchiveDesign.borderColor(context),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (iconUrl.isNotEmpty) ...[
              ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(9)),
                child: Image.network(
                  iconUrl,
                  width: 17,
                  height: 17,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Icon(
                    CupertinoIcons.square_stack_3d_up,
                    size: 14,
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurface.withValues(alpha: 0.68),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurface.withValues(alpha: 0.84),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
