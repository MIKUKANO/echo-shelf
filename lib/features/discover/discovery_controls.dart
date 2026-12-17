import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/archive_design.dart';

/// The labels come from the source. Icons are only presentation hints.
IconData _topicIcon(String title) {
  for (final entry in const {
    '玄幻': CupertinoIcons.sparkles,
    '悬疑': CupertinoIcons.eye,
    '都市': CupertinoIcons.building_2_fill,
    '言情': CupertinoIcons.heart,
    '历史': CupertinoIcons.hourglass,
    '科幻': CupertinoIcons.rocket,
    '儿童': CupertinoIcons.smiley,
    '评书': CupertinoIcons.mic,
    '相声': CupertinoIcons.person_2,
    '文学': CupertinoIcons.book,
  }.entries) {
    if (title.contains(entry.key)) return entry.value;
  }
  return CupertinoIcons.bookmark;
}

class DiscoveryShortcuts extends StatelessWidget {
  const DiscoveryShortcuts(
      {super.key,
      required this.categories,
      required this.rankings,
      required this.onCategory,
      required this.onRanking,
      required this.selected});
  final List<DiscoveryFeed> categories, rankings;
  final ValueChanged<DiscoveryFeed> onCategory, onRanking;
  final DiscoveryFeed? selected;

  Future<void> _choose(BuildContext context, bool charts) async {
    final feeds = charts ? rankings : categories;
    final choice = await showModalBottomSheet<DiscoveryFeed>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
          child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          ArchiveSectionHeader(title: charts ? '全部榜单' : '全部分类'),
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
      (charts ? onRanking : onCategory)(choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty && rankings.length <= 4) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(builder: (context, box) {
      final theme = Theme.of(context);
      final size = MediaQuery.textScalerOf(context).scale(13);
      final n = (box.maxWidth / (size * 3 + 18)).floor().clamp(2, 6);
      final quick = categories
          .take(n - (categories.isEmpty ? 0 : 1) - (rankings.isEmpty ? 0 : 1));
      Widget item(String title, IconData icon, Color color, VoidCallback tap,
          {bool active = false}) {
        final fg = theme.brightness == Brightness.dark
            ? Color.lerp(color, Colors.white, .48)!
            : color;
        return Expanded(
            child: Semantics(
                button: true,
                selected: active,
                child: InkWell(
                    onTap: tap,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Column(children: [
                          DecoratedBox(
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  color:
                                      fg.withValues(alpha: active ? .22 : .10)),
                              child: SizedBox.square(
                                  dimension: 42,
                                  child: Icon(icon, color: fg, size: 22))),
                          const SizedBox(height: 5),
                          Text(title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500)),
                        ])))));
      }

      if (categories.isEmpty) {
        return Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
                onPressed: () => _choose(context, true),
                icon: const Icon(CupertinoIcons.chart_bar, size: 18),
                label: const Text('全部榜单')));
      }
      const accents = [
        Color(0xff665499),
        Color(0xff236480),
        Color(0xff39796a),
        Color(0xffa44c65)
      ];
      return Row(children: [
        item('分类', CupertinoIcons.square_grid_2x2, theme.colorScheme.primary,
            () => _choose(context, false)),
        if (rankings.isNotEmpty)
          item('榜单', CupertinoIcons.chart_bar_fill, const Color(0xffb55b2b),
              () => _choose(context, true)),
        for (final (i, feed) in quick.indexed)
          item(feed.title, _topicIcon(feed.title), accents[i % accents.length],
              () => onCategory(feed),
              active: feed == selected),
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
                                    const BoxConstraints(minHeight: 48),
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
