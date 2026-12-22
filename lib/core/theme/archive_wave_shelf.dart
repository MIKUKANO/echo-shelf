import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/audiobook.dart';
import 'archive_design.dart';
import 'book_cover_card.dart';

/// A horizontal row of books. Positions are expressed in spine pitches, so a
/// resize changes only the projection and preserves the selected volume.
class ArchiveWaveShelf extends StatefulWidget {
  const ArchiveWaveShelf(
      {super.key,
      required this.books,
      required this.onOpen,
      this.onBookMenu,
      this.hasRankBar = false,
      this.progressLabel,
      this.sourceLabel});
  final List<Audiobook> books;
  final bool hasRankBar;
  final ValueChanged<Audiobook>? onBookMenu;
  final ValueChanged<Audiobook> onOpen;
  final String? Function(Audiobook)? progressLabel, sourceLabel;
  @override
  State<ArchiveWaveShelf> createState() => _ArchiveWaveShelfState();
}

class _ArchiveWaveShelfState extends State<ArchiveWaveShelf>
    with SingleTickerProviderStateMixin {
  late final _position = AnimationController.unbounded(vsync: this, value: 0);
  int? _target;
  int get _lane => _position.value.round();
  @override
  void didUpdateWidget(ArchiveWaveShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.books.isEmpty ||
        widget.books.isEmpty ||
        identical(widget.books, oldWidget.books)) {
      return;
    }
    final book = oldWidget.books[_lane % oldWidget.books.length];
    final current = widget.books[_lane % widget.books.length];
    if (current.id == book.id && current.sourceId == book.sourceId) return;
    final next = widget.books
        .indexWhere((b) => b.id == book.id && b.sourceId == book.sourceId);
    _target = null;
    _position.value = math.max(0, next).toDouble();
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _snap(int lane) {
    _target = lane;
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = lane.toDouble();
      _target = null;
      return;
    }
    _position
        .animateTo(lane.toDouble(),
            duration: const Duration(milliseconds: 340),
            curve: Curves.easeOutCubic)
        .whenComplete(() {
      _target = null;
    });
  }

  void _step(int delta) => _snap((_target ?? _lane) + delta);
  @override
  Widget build(BuildContext context) {
    final books = widget.books;
    if (books.isEmpty) return const SizedBox.shrink();
    final multiple = books.length > 1;
    final ink = Theme.of(context).colorScheme.onSurface;
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: LayoutBuilder(builder: (context, box) {
              final media = MediaQuery.of(context);
              final available = media.size.height -
                  media.padding.vertical -
                  338 -
                  (widget.hasRankBar
                      ? (media.size.height < 740 ? 40 : 84)
                      : 0) -
                  (media.textScaler.scale(17) - 17) * 3;
              final compact =
                  media.size.height - media.padding.vertical < 700 &&
                      multiple &&
                      widget.hasRankBar;
              final g = _ShelfSize(box.maxWidth, available, widget.hasRankBar);
              return AnimatedBuilder(
                  animation: _position,
                  builder: (context, _) {
                    final focus = _position.value;
                    final index = _lane % books.length;
                    final book = books[index];
                    final byline = [
                      book.author.isNotEmpty ? book.author : book.narrator,
                      if (book.totalChapters > 0) '共 ${book.totalChapters} 集',
                      widget.progressLabel?.call(book) ??
                          widget.sourceLabel?.call(book) ??
                          ''
                    ].where((e) => e.isNotEmpty).join('   ·   ');
                    final slots = <int, Offset>{};
                    final radius =
                        multiple ? (g.width / g.pitch / 2).ceil() + 5 : 0;
                    for (var i = _lane - radius; i <= _lane + radius; i++) {
                      final p = g.origin(i - focus);
                      if (p.dx < g.width && p.dx + g.depth.dx + g.spine > 0) {
                        slots[i] = p;
                      }
                    }
                    final menu = widget.onBookMenu;
                    int? laneAt(Offset position) {
                      for (final lane in slots.keys.toList().reversed) {
                        if (g.outline.contains(position - slots[lane]!)) {
                          return lane;
                        }
                      }
                      return null;
                    }

                    final details = InkWell(
                        onLongPress: menu == null ? null : () => menu(book),
                        onTap: () => widget.onOpen(book),
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 60),
                            child: Row(children: [
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(book.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 17,
                                            height: 1.35,
                                            fontWeight: FontWeight.w500,
                                            color: ink)),
                                    if (byline.isNotEmpty)
                                      Text(byline,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 12.5,
                                              height: 1.45,
                                              color:
                                                  ink.withValues(alpha: .8))),
                                  ])),
                              const SizedBox(width: 12),
                              if (menu != null)
                                IconButton(
                                    tooltip: '管理 · ${book.title}',
                                    icon: const Icon(CupertinoIcons.ellipsis),
                                    onPressed: () => menu(book))
                              else if (!compact)
                                const Icon(CupertinoIcons.arrow_up_right,
                                    size: 19),
                            ])));
                    final pager = Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                              tooltip: '上一本',
                              icon: const Icon(CupertinoIcons.chevron_left,
                                  size: 14),
                              onPressed: () => _step(-1)),
                          Text(
                              "${(index + 1).toString().padLeft(2, '0')} / ${books.length.toString().padLeft(2, '0')}",
                              style: ArchiveDesign.codeStyle(context)),
                          IconButton(
                              tooltip: '下一本',
                              icon: const Icon(CupertinoIcons.chevron_right,
                                  size: 14),
                              onPressed: () => _step(1)),
                        ]);
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 5),
                          Semantics(
                              label: book.title,
                              value: '${index + 1} / ${books.length}',
                              increasedValue: multiple
                                  ? '${(index + 1) % books.length + 1} / ${books.length}'
                                  : null,
                              decreasedValue: multiple
                                  ? '${(index - 1) % books.length + 1} / ${books.length}'
                                  : null,
                              onIncrease: multiple ? () => _step(1) : null,
                              onDecrease: multiple ? () => _step(-1) : null,
                              onTap: () => widget.onOpen(book),
                              child: ExcludeSemantics(
                                  child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragStart: multiple
                                    ? (_) {
                                        _target = null;
                                        _position.stop();
                                      }
                                    : null,
                                onHorizontalDragUpdate: multiple
                                    ? (d) {
                                        _position.value -= d.delta.dx / g.pitch;
                                      }
                                    : null,
                                onHorizontalDragEnd: multiple
                                    ? (d) => _snap((_position.value -
                                            (d.velocity.pixelsPerSecond.dx *
                                                    .09 /
                                                    g.pitch)
                                                .clamp(-5.0, 5.0))
                                        .round())
                                    : null,
                                onHorizontalDragCancel:
                                    multiple ? () => _snap(_lane) : null,
                                onLongPressStart: menu == null
                                    ? null
                                    : (d) {
                                        final lane = laneAt(d.localPosition);
                                        if (lane != null) {
                                          menu(books[lane % books.length]);
                                        }
                                      },
                                onTapUp: (d) {
                                  final lane = laneAt(d.localPosition);
                                  if (lane == null) return;
                                  if (lane == _lane) {
                                    widget.onOpen(book);
                                  } else {
                                    _snap(lane);
                                  }
                                },
                                child: SizedBox(
                                    height: g.rowHeight,
                                    child: ClipRect(
                                        child: Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                          for (final entry in slots.entries)
                                            Positioned(
                                                key: ValueKey(entry.key),
                                                left: entry.value.dx,
                                                top: entry.value.dy,
                                                width: g.spine + g.depth.dx,
                                                height: g.height,
                                                child: RepaintBoundary(
                                                    child: _Volume(
                                                        displayCover:
                                                            (entry.key - focus)
                                                                    .abs() <
                                                                1.6,
                                                        book: books[entry.key %
                                                            books.length],
                                                        number: entry.key %
                                                                books.length +
                                                            1,
                                                        g: g))),
                                        ]))),
                              ))),
                          if (compact)
                            Row(children: [Expanded(child: details), pager])
                          else ...[details, if (multiple) pager],
                        ]);
                  });
            })));
  }
}

class _ShelfSize {
  _ShelfSize(this.width, this.available, this.ranked);
  final bool ranked;
  final double available;
  final double width;
  late final spine = (width * .043).clamp(14.0, 18.0);
  late final pitch = spine + 11;
  // Keep the page controls above the dock on short screens. The rail
  // needs at least 42 logical pixels below the last spine.
  late final cover = math.min((width * .32).clamp(100.0, 128.0),
      ((available - 96) / 2.55).clamp(ranked ? 60.0 : 80.0, 128.0));
  late final height = (cover - 20) * 166 / 118 + 54;
  late final depth = Offset(cover * .66, -cover * .30);
  late final base = 12 - depth.dy + height * .60;
  late final rowHeight =
      base + height + (available - base - height).clamp(42.0, 60.0);
  late final edge = Offset(spine, 0);
  late final outline = Path()
    ..addPolygon([
      Offset.zero,
      depth,
      edge + depth,
      edge + depth + Offset(0, height),
      Offset(spine, height),
      Offset(0, height)
    ], true);
  Offset origin(double distance) {
    final d = distance.clamp(-7.0, 7.0);
    final t = math.cos(math.min(1.0, d.abs() / 1.48) * math.pi / 2);
    final weight = t * t;
    final lift = weight * weight * (3 - 2 * weight);
    final shift = depth * (.84 * weight * (1.24 - .24 * weight));
    return Offset(
            (width - spine - depth.dx) / 2 + depth.dx * .84 + distance * pitch,
            base + d * (2.5 + d * .45) - height * .6 * lift) -
        shift;
  }
}

class _Volume extends StatelessWidget {
  final bool displayCover;
  const _Volume(
      {required this.displayCover,
      required this.book,
      required this.g,
      required this.number});
  final Audiobook book;
  final _ShelfSize g;
  final int number;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = Theme.of(context).colorScheme.onSurface;
    final line = ink.withValues(alpha: .19);
    final digits = number.toString().padLeft(2, '0');
    final title = book.title
        .replaceAll(RegExp(r'\s+'), '')
        .characters
        .take(10)
        .join('\n');
    final small = Theme.of(context)
        .textTheme
        .bodySmall!
        .copyWith(fontSize: 9, height: 1.1, letterSpacing: .6);
    return MediaQuery.withNoTextScaling(
        child: DefaultTextStyle(
            style: small.copyWith(color: ink),
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                  child: CustomPaint(painter: _PageTop(g, dark, line))),
              Positioned(
                  left: g.spine,
                  top: 0,
                  width: g.cover,
                  height: g.height,
                  child: Transform(
                      transform: Matrix4.identity()
                        ..setEntry(0, 0, .66)
                        ..setEntry(1, 0, -.30),
                      child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 8),
                          decoration: BoxDecoration(
                              color: dark
                                  ? const Color(0xff242933)
                                  : const Color(0xfff9fcff),
                              border: Border.all(color: line, width: .7)),
                          child: !displayCover
                              ? null
                              : g.cover < 84
                                  ? FittedBox(
                                      fit: BoxFit.fill,
                                      child: SizedBox(
                                          width: 76,
                                          height: 142,
                                          child: _CoverLabel(
                                              book: book, number: number)))
                                  : _CoverLabel(book: book, number: number)))),
              Positioned(
                  left: 0,
                  top: 0,
                  width: g.spine,
                  height: g.height,
                  child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                          color: dark
                              ? const Color(0xff34363a)
                              : const Color(0xfff4f1e9),
                          border: Border.all(color: line, width: .65)),
                      child: Column(children: [
                        FittedBox(child: Text(digits)),
                        Expanded(
                            child: Center(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(title,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            fontSize: 10,
                                            height: 1.12,
                                            letterSpacing: 0))))),
                        Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                    width: .7,
                                    color: ink.withValues(alpha: .62)))),
                      ]))),
            ])));
  }
}

class _CoverLabel extends StatelessWidget {
  const _CoverLabel({required this.book, required this.number});
  final Audiobook book;
  final int number;
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('第 $number 本'),
      const SizedBox(height: 7),
      Expanded(
          child: book.coverUrl.isNotEmpty ||
                  BookAssetScope.of(context)?.coverPath(book) != null
              ? BookCoverImage(book: book)
              : Container(
                  padding: const EdgeInsets.fromLTRB(7, 7, 7, 15),
                  decoration: BoxDecoration(
                      color: const Color(0xff222222),
                      borderRadius: BorderRadius.circular(3)),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14,
                                height: 1.3,
                                color: Colors.white)),
                        const SizedBox(height: 8),
                        Text(book.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 9, color: Colors.white70)),
                      ]),
                )),
      const SizedBox(height: 12),
    ]);
  }
}

class _PageTop extends CustomPainter {
  const _PageTop(this.g, this.dark, this.line);
  final _ShelfSize g;
  final bool dark;
  final Color line;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addPolygon([Offset.zero, g.edge, g.edge + g.depth, g.depth], true);
    canvas.drawPath(
        path,
        Paint()
          ..color = dark ? const Color(0xff424347) : const Color(0xfff8f6ef));
    canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6);
  }

  @override
  bool shouldRepaint(_PageTop oldDelegate) =>
      oldDelegate.g.width != g.width ||
      oldDelegate.dark != dark ||
      oldDelegate.line != line;
}

/// Crisp archival line-art illustration rendered when the bookshelf has no entries.
class ArchiveShelfEmptyArt extends StatelessWidget {
  const ArchiveShelfEmptyArt({super.key, this.size = 76});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ShelfLineArtPainter(
          accent: colorScheme.primary,
          ink: ArchiveDesign.borderColor(context),
        ),
      ),
    );
  }
}

class _ShelfLineArtPainter extends CustomPainter {
  const _ShelfLineArtPainter({required this.accent, required this.ink});

  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final basePaint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final accentPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final fillPaint = Paint()
      ..color = accent.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;

    final shelfY = size.height * 0.78;
    canvas.drawLine(
      Offset(size.width * 0.1, shelfY),
      Offset(size.width * 0.9, shelfY),
      basePaint,
    );

    // Standing volumes.
    final book1 = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.2,
        size.height * 0.24,
        size.width * 0.15,
        shelfY - size.height * 0.24,
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(book1, fillPaint);
    canvas.drawRRect(book1, accentPaint);

    final book2 = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.38,
        size.height * 0.30,
        size.width * 0.14,
        shelfY - size.height * 0.30,
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(book2, basePaint);

    // Leaning extracted volume.
    canvas.save();
    canvas.translate(size.width * 0.62, shelfY);
    canvas.rotate(-0.22);
    final book3 = RRect.fromRectAndRadius(
      Rect.fromLTWH(
          0, -size.height * 0.44, size.width * 0.15, size.height * 0.44),
      const Radius.circular(2),
    );
    canvas.drawRRect(book3, fillPaint);
    canvas.drawRRect(book3, accentPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShelfLineArtPainter oldDelegate) {
    return oldDelegate.accent != accent || oldDelegate.ink != ink;
  }
}

/// Shared jump target below a wave shelf, clear of the floating bottom dock.
class ArchiveListLink extends StatelessWidget {
  const ArchiveListLink({super.key, required this.inset, required this.count});
  final double inset;
  final int count;
  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(builder: (context, limits) {
      final remaining =
          limits.viewportMainAxisExtent - limits.precedingScrollExtent;
      return SliverToBoxAdapter(
          child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 8, inset, 0),
              child: SizedBox(
                  height: (remaining - 30).clamp(52.0, 122.0),
                  child: Align(
                      alignment: Alignment.topCenter,
                      child: Builder(builder: _link)))));
    });
  }

  Widget _link(BuildContext context) => InkWell(
      onTap: () => Scrollable.ensureVisible(context,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic),
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
          height: 44,
          child: Row(children: [
            const Expanded(child: ArchiveIndexLine('02', '全部书籍')),
            const SizedBox(width: 12),
            Text('$count 本', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(width: 6),
            const Icon(CupertinoIcons.chevron_down, size: 13),
          ])));
}
