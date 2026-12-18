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
      required this.selected});
  final List<DiscoveryFeed> categories, rankings, accountFeeds;
  final ValueChanged<DiscoveryFeed> onCategory, onRanking;
  final DiscoveryFeed? selected;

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
      final reserve = MediaQuery.textScalerOf(context).scale(68) + 24;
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
                  if (categories.length <= 2 && accountFeeds.isEmpty)
                    for (final feed in categories)
                      link(feed.title, () => onCategory(feed),
                          active: selected == feed),
                ]))),
      ]);
    });
  }
}

class DiscoveryTabs extends StatefulWidget {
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
  State<DiscoveryTabs> createState() => _DiscoveryTabsState();
}

class _DiscoveryTabsState extends State<DiscoveryTabs> {
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    _revealTab();
  }

  @override
  void didUpdateWidget(DiscoveryTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _revealTab();
  }

  void _revealTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tab = _current.currentContext;
      if (tab == null) return;
      Scrollable.of(tab).position.ensureVisible(tab.findRenderObject()!,
          alignment: .5, duration: const Duration(milliseconds: 200));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = widget.active;
    final items = <DiscoveryFeed?>[
      if (widget.showLatest) null,
      ...widget.rankings
    ];
    final period = widget.period;
    final periods = active?.periods ?? const <String, String>{};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final feed in items)
              Builder(builder: (ctx) {
                final selected = active == feed;
                return Semantics(
                    key: selected ? _current : null,
                    selected: selected,
                    button: true,
                    child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => widget.onSelect(feed),
                        child: Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 40),
                                child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(feed?.title ?? '精选',
                                          style: TextStyle(
                                              fontSize: selected ? 18 : 16,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: selected
                                                  ? colors.onSurface
                                                  : colors.onSurfaceVariant)),
                                      const SizedBox(height: 4),
                                      Container(
                                          width: 22,
                                          height: 3,
                                          decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              color:
                                                  selected && items.length > 1
                                                      ? colors.primary
                                                      : Colors.transparent)),
                                    ])))));
              }),
          ])),
      if (periods.length > 1)
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final option in periods.entries)
                Semantics(
                    selected: option.key == period,
                    button: true,
                    child: InkWell(
                        onTap: () => widget.onPeriod(option.key),
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(0, 4, 8, 6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 6),
                              decoration: BoxDecoration(
                                  color: option.key == period
                                      ? colors.primary
                                      : colors.surfaceContainer,
                                  borderRadius: BorderRadius.circular(20)),
                              child: Text(option.value,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: option.key == period
                                          ? colors.onPrimary
                                          : colors.onSurfaceVariant)),
                            )))),
            ])),
    ]);
  }
}
