import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/audiobook.dart';
import 'app_typography.dart';
import 'archive_design.dart';
import 'book_cover_card.dart';
import 'glass_controls.dart';

/// 3D archival extraction wave bookshelf driven solely by horizontal scroll offset.
class ArchiveWaveShelf extends StatefulWidget {
  const ArchiveWaveShelf({
    super.key,
    required this.books,
    required this.onOpen,
    this.sourceLabel,
    this.progressLabel,
    this.sectionCode = 'ARCHIVE · WAVE SHELF',
  });

  final List<Audiobook> books;
  final ValueChanged<Audiobook> onOpen;
  final String? Function(Audiobook book)? sourceLabel;
  final String? Function(Audiobook book)? progressLabel;
  final String sectionCode;

  @override
  State<ArchiveWaveShelf> createState() => _ArchiveWaveShelfState();
}

class _ArchiveWaveShelfState extends State<ArchiveWaveShelf> {
  static const double _itemStride = 46.0;
  static const double _coverWidth = 104.0;
  static const double _coverHeight = 144.0;

  late final ScrollController _scrollController = ScrollController();
  late final ValueNotifier<int> _activeIndex = ValueNotifier<int>(0);
  double _scrollOffset = 0.0;
  int _lastDetent = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant ArchiveWaveShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.books.isEmpty) {
      _activeIndex.value = 0;
    } else if (_activeIndex.value >= widget.books.length) {
      _activeIndex.value = widget.books.length - 1;
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients || widget.books.isEmpty) return;
    _scrollOffset = _scrollController.offset;
    final nextIndex = (_scrollOffset / _itemStride)
        .round()
        .clamp(0, widget.books.length - 1);
    if (nextIndex != _lastDetent) {
      _lastDetent = nextIndex;
      HapticFeedback.selectionClick();
    }
    if (_activeIndex.value != nextIndex) {
      _activeIndex.value = nextIndex;
    }
  }

  void _focusBook(int index) {
    if (!_scrollController.hasClients || widget.books.isEmpty) return;
    final target = (index * _itemStride).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _activeIndex.dispose();
    super.dispose();
  }

  double _extractWeight(double distance) {
    final normalized = (distance / 1.45).clamp(-1.0, 1.0);
    final cosine = math.cos(normalized * math.pi / 2.0);
    return cosine * cosine;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.books.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRect(
          child: SizedBox(
            height: 226,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final centerX = width / 2.0;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Subtle archival shelf ledge behind the extracted volumes.
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 20,
                      child: Container(
                        height: 10,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              ArchiveDesign.borderColor(context)
                                  .withValues(alpha: 0.45),
                              Colors.transparent,
                            ],
                          ),
                          border: Border(
                            top: BorderSide(
                              color: ArchiveDesign.borderColor(context),
                              width: 0.9,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Wave deck rendered in back-to-front order by distance to focus.
                    AnimatedBuilder(
                      animation: _scrollController,
                      builder: (context, _) {
                        final offset = _scrollController.hasClients
                            ? _scrollController.offset
                            : _scrollOffset;
                        final centerFloat = offset / _itemStride;

                        final visible = <({int index, double dist})>[];
                        for (var i = 0; i < widget.books.length; i++) {
                          final dist = i - centerFloat;
                          if (dist.abs() <= 6.5) {
                            visible.add((index: i, dist: dist));
                          }
                        }
                        visible.sort(
                          (a, b) => b.dist.abs().compareTo(a.dist.abs()),
                        );

                        return Stack(
                          clipBehavior: Clip.none,
                          children: visible.map((entry) {
                            final index = entry.index;
                            final dist = entry.dist;
                            final book = widget.books[index];
                            final weight = _extractWeight(dist);
                            final spineCurve = (dist.clamp(-6.0, 6.0)).abs();

                            final xShift = dist * 34.0 +
                                (dist == 0 ? 0.0 : dist.sign * weight * 14.0);
                            final xCenter = centerX + xShift;
                            final liftY = -weight * 24.0 +
                                (1.0 - weight) * (spineCurve * 2.2);
                            final scale = 0.80 + 0.22 * weight;
                            final yaw =
                                (dist.clamp(-3.0, 3.0) * -0.18) * (1.0 - weight);

                            final transform = Matrix4.identity()
                              ..setEntry(3, 2, 0.0014)
                              ..rotateY(yaw);

                            final badge = widget.sourceLabel?.call(book);

                            return Positioned(
                              left: xCenter - (_coverWidth / 2.0),
                              top: 40.0 + liftY,
                              width: _coverWidth,
                              height: _coverHeight,
                              child: Transform.scale(
                                scale: scale,
                                alignment: Alignment.bottomCenter,
                                child: Transform(
                                  transform: transform,
                                  alignment: Alignment.center,
                                  child: _WaveVolumeCard(
                                    book: book,
                                    extractWeight: weight,
                                    sourceLabel: badge,
                                    isDark: isDark,
                                    accent: colorScheme.primary,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    // Transparent horizontal scroll track with accurate center-cover hit detection.
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapUp: (details) {
                          if (widget.books.isEmpty) return;
                          HapticFeedback.selectionClick();
                          final dx = details.localPosition.dx - centerX;
                          final activeIdx = _activeIndex.value
                              .clamp(0, widget.books.length - 1);
                          if (dx.abs() <= _coverWidth * 0.58) {
                            widget.onOpen(widget.books[activeIdx]);
                            return;
                          }
                          final offset = _scrollController.hasClients
                              ? _scrollController.offset
                              : _scrollOffset;
                          final centerFloat = offset / _itemStride;
                          final target = (centerFloat + dx / 36.0)
                              .round()
                              .clamp(0, widget.books.length - 1);
                          if (target == activeIdx) {
                            widget.onOpen(widget.books[activeIdx]);
                          } else {
                            _focusBook(target);
                          }
                        },
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          controller: _scrollController,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: math.max(
                              0.0,
                              (width - _itemStride) / 2.0,
                            ),
                          ),
                          itemCount: widget.books.length,
                          itemBuilder: (context, index) => const SizedBox(
                            width: _itemStride,
                            height: 226,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<int>(
          valueListenable: _activeIndex,
          builder: (context, activeIdx, _) {
            final safeIdx = activeIdx.clamp(0, widget.books.length - 1);
            final book = widget.books[safeIdx];
            final progress = widget.progressLabel?.call(book);
            final indexCode =
                '${(safeIdx + 1).toString().padLeft(2, '0')} / ${widget.books.length.toString().padLeft(2, '0')}';

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ArchivePanel(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                onTap: () => widget.onOpen(book),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                '${widget.sectionCode} · $indexCode',
                                style: ArchiveDesign.codeStyle(
                                  context,
                                  color: colorScheme.primary,
                                ),
                              ),
                              if (progress != null && progress.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    progress,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ArchiveDesign.codeStyle(context),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (book.author.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              book.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption(context),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    GlassPillButton(
                      label: '打开',
                      icon: CupertinoIcons.book_fill,
                      selected: true,
                      onTap: () => widget.onOpen(book),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _WaveVolumeCard extends StatelessWidget {
  const _WaveVolumeCard({
    required this.book,
    required this.extractWeight,
    required this.isDark,
    required this.accent,
    this.sourceLabel,
  });

  final Audiobook book;
  final double extractWeight;
  final bool isDark;
  final Color accent;
  final String? sourceLabel;

  @override
  Widget build(BuildContext context) {
    final spineOpacity = (1.0 - extractWeight * 0.85).clamp(0.12, 1.0);
    final shadowAlpha = isDark
        ? (0.28 + 0.24 * extractWeight)
        : (0.10 + 0.14 * extractWeight);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(
          Radius.circular(ArchiveDesign.coverRadius),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: shadowAlpha),
            blurRadius: 10 + 10 * extractWeight,
            offset: Offset(0, 4 + 5 * extractWeight),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          BookCoverImage(book: book),
          // Left spine strip displaying condensed vertical title when nested in the stack.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 16,
            child: IgnorePointer(
              child: Opacity(
                opacity: spineOpacity,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(ArchiveDesign.coverRadius),
                    ),
                    gradient: LinearGradient(
                      colors: [
                        Color.lerp(accent, Colors.black, 0.28)!
                            .withValues(alpha: 0.9),
                        accent.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                  child: Center(
                    child: Text(
                      _verticalSpineTitle(book.title),
                      textAlign: TextAlign.center,
                      maxLines: 7,
                      overflow: TextOverflow.clip,
                      style: const TextStyle(
                        fontSize: 8.5,
                        height: 1.08,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (sourceLabel != null &&
              sourceLabel!.isNotEmpty &&
              extractWeight > 0.5)
            Positioned(
              top: 5,
              right: 5,
              child: Opacity(
                opacity: ((extractWeight - 0.5) * 2.0).clamp(0.0, 1.0),
                child: BookSourceBadge(label: sourceLabel!),
              ),
            ),
        ],
      ),
    );
  }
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
      Rect.fromLTWH(0, -size.height * 0.44, size.width * 0.15, size.height * 0.44),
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

String _verticalSpineTitle(String rawTitle) {
  final compact = rawTitle.trim().replaceAll(RegExp(r'\s+'), '');
  if (compact.isEmpty) return '';
  final runes = compact.runes.take(6).map(String.fromCharCode).toList();
  return runes.join('\n');
}
