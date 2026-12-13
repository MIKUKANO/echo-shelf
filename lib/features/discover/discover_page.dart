import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/source_manifest.dart';
import '../../core/source/providers/declarative_api_provider.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/book_cover_card.dart';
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
                title: Text('发现', style: AppTypography.pageTitle(context)),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 170),
                sliver: SliverToBoxAdapter(
                  child: Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          const BorderRadius.all(Radius.circular(20)),
                      side: BorderSide(
                        color: colorScheme.onSurface.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            Icons.extension_off_outlined,
                            size: 40,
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
                          FilledButton.icon(
                            onPressed: widget.onGoToSources,
                            icon: const Icon(Icons.extension_rounded),
                            label: const Text('前往音源页安装'),
                          ),
                        ],
                      ),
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
                title: Text('发现', style: AppTypography.pageTitle(context)),
                actions: [
                  IconButton(
                    tooltip: '加载当前音源内容',
                    onPressed: _loading
                        ? null
                        : () => _loadFromSelectedSource(selectedManifest),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 170),
                sliver: SliverList.list(
                  children: [
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) =>
                          _loadFromSelectedSource(selectedManifest),
                      decoration: InputDecoration(
                        hintText: '搜索「${selectedManifest.name}」有声书或播客…',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: IconButton(
                          tooltip: '搜索',
                          onPressed: () =>
                              _loadFromSelectedSource(selectedManifest),
                          icon: const Icon(Icons.arrow_forward_rounded),
                        ),
                        filled: true,
                        fillColor:
                            colorScheme.onSurface.withValues(alpha: 0.05),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                          borderSide: BorderSide.none,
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
                            child: ChoiceChip(
                              label: Text(source.name),
                              selected: selected,
                              onSelected: (isSelected) {
                                if (!isSelected) return;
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
                      Card(
                        elevation: 0,
                        child: Padding(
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
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                children: [
                                  if (_authRequiredError)
                                    FilledButton.icon(
                                      onPressed: () async {
                                        final saved =
                                            await showSourceConfigSheet(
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
                                      icon: const Icon(Icons.login_rounded),
                                      label: const Text('去登录 / 配置'),
                                    ),
                                  OutlinedButton(
                                    onPressed: () =>
                                        _loadFromSelectedSource(selectedManifest),
                                    child: const Text('重试'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (!_hasLoadedOnce)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              const BorderRadius.all(Radius.circular(16)),
                          side: BorderSide(
                            color:
                                colorScheme.onSurface.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              Text(
                                selectedManifest.description,
                                textAlign: TextAlign.center,
                                style: AppTypography.mutedBody(context),
                              ),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                onPressed: () =>
                                    _loadFromSelectedSource(selectedManifest),
                                icon: const Icon(Icons.explore_rounded),
                                label: Text('浏览「${selectedManifest.name}」'),
                              ),
                            ],
                          ),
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
                    else
                      ..._results.map(
                        (book) => BookCoverListTile(
                          book: book,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => BookDetailPage(
                                  book: book,
                                  controller: widget.controller,
                                ),
                              ),
                            );
                          },
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            color: colorScheme.onSurface.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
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

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        side: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.08)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.tune_rounded, size: 32, color: colorScheme.primary),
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
            FilledButton.icon(
              onPressed: onConfigure,
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('立即配置'),
            ),
          ],
        ),
      ),
    );
  }
}
