import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/archive_design.dart';

class DiscoveryShortcuts extends StatelessWidget {
  const DiscoveryShortcuts(
      {super.key,
      required this.categories,
      required this.accountFeeds,
      required this.rankings,
      required this.onCategory,
      required this.onRanking,
      required this.onFilter,
      required this.selected});
  final List<DiscoveryFeed> categories, rankings, accountFeeds;
  final ValueChanged<DiscoveryFeed> onCategory, onRanking;
  final DiscoveryFeed? selected;
  final VoidCallback onFilter;

  Future<void> _choose(
      BuildContext context, String label, List<DiscoveryFeed> feeds) async {
    final choice = await showModalBottomSheet<DiscoveryFeed>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
          child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          ArchiveSectionHeader(title: label),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 8, children: [
            for (final feed in feeds)
              ChoiceChip(
                showCheckmark: false,
                selected: feed == selected,
                label: Text(feed.title),
                onSelected: (_) => Navigator.pop(ctx, feed),
              ),
          ]),
        ],
      )),
    );
    if (choice != null && context.mounted) {
      (feeds == rankings ? onRanking : onCategory)(choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget link(String text, VoidCallback tap,
        {IconData? icon, bool active = false}) {
      final color = active ? colors.primary : colors.onSurfaceVariant;
      return Semantics(
          button: true,
          selected: active,
          child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: tap,
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 42),
                      child: Row(children: [
                        if (icon != null) ...[
                          Icon(icon, size: 15, color: color),
                          const SizedBox(width: 5)
                        ],
                        Text(text,
                            style: TextStyle(
                                fontSize: 13,
                                color: color,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500)),
                      ])))));
    }

    return LayoutBuilder(builder: (context, box) {
      final reserve = MediaQuery.textScalerOf(context).scale(64) + 62;
      return Row(children: [
        const Expanded(child: ArchiveIndexLine('01', '书目')),
        const SizedBox(width: 6),
        ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth:
                    (box.maxWidth - reserve).clamp(0.0, box.maxWidth * .8)),
            child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  if (categories.isNotEmpty)
                    link('分类', () => _choose(context, '全部分类', categories),
                        icon: CupertinoIcons.square_grid_2x2,
                        active: categories.contains(selected)),
                  if (rankings.isNotEmpty)
                    link('榜单', () => _choose(context, '全部榜单', rankings),
                        icon: CupertinoIcons.chart_bar,
                        active: rankings.contains(selected)),
                  if (accountFeeds.isNotEmpty)
                    link('个人', () => _choose(context, '音源书房', accountFeeds),
                        icon: CupertinoIcons.person,
                        active: accountFeeds.contains(selected)),
                ]))),
        IconButton(
            tooltip: '筛选',
            onPressed: onFilter,
            icon: const Icon(CupertinoIcons.line_horizontal_3_decrease,
                size: 19)),
      ]);
    });
  }
}

class DiscoveryTabs extends StatelessWidget {
  const DiscoveryTabs(
      {super.key,
      required this.rankings,
      required this.showLatest,
      required this.active,
      required this.period,
      required this.onSelect,
      required this.onPeriod});
  final List<DiscoveryFeed> rankings;
  final bool showLatest;
  final DiscoveryFeed? active;
  final String period;
  final ValueChanged<DiscoveryFeed?> onSelect;
  final ValueChanged<String> onPeriod;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = <DiscoveryFeed?>[if (showLatest) null, ...rankings];
    final periods = active?.periods ?? const <String, String>{};
    final title = PopupMenuButton<int>(
        enabled: items.length > 1,
        tooltip: '切换榜单',
        position: PopupMenuPosition.under,
        onSelected: (index) => onSelect(items[index]),
        itemBuilder: (_) => [
              for (final (index, feed) in items.indexed)
                PopupMenuItem(
                    value: index,
                    child: Row(children: [
                      Expanded(child: Text(feed?.title ?? '精选')),
                      if (feed == active)
                        const Icon(CupertinoIcons.checkmark, size: 16)
                    ])),
            ],
        child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                  child: Text(active?.title ?? '精选',
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 20,
                          color: colors.onSurface))),
              if (items.length > 1) ...[
                const SizedBox(width: 7),
                Icon(CupertinoIcons.chevron_down,
                    size: 14, color: colors.onSurfaceVariant)
              ]
            ])));
    if (periods.length < 2) {
      return Align(alignment: Alignment.centerLeft, child: title);
    }
    final ranges = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final entry in periods.entries)
            Semantics(
                button: true,
                selected: entry.key == period,
                child: InkWell(
                    onTap: () => onPeriod(entry.key),
                    borderRadius: BorderRadius.circular(9),
                    child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: 47, minHeight: 44),
                        child: Center(
                            child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                    color: entry.key == period
                                        ? colors.onSurface
                                            .withValues(alpha: .09)
                                        : null,
                                    borderRadius: BorderRadius.circular(8)),
                                child: Text(entry.value,
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: entry.key == period
                                            ? colors.onSurface
                                            : colors.onSurfaceVariant,
                                        fontWeight: entry.key == period
                                            ? FontWeight.w700
                                            : FontWeight.w400)))))))
        ]));
    return LayoutBuilder(builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(13) > 16;
      if (large ||
          periods.length > 3 ||
          (active?.title.characters.length ?? 0) > 5) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, ranges]);
      }
      return Row(children: [
        Expanded(child: title),
        const SizedBox(width: 8),
        ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .56),
            child: ranges)
      ]);
    });
  }
}
