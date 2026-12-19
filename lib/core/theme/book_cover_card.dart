import 'dart:io';
import 'dart:async';
import '../storage/book_asset_cache.dart';

import 'package:flutter/material.dart';

import '../models/audiobook.dart';
import 'app_typography.dart';
import 'archive_design.dart';
import 'glass_controls.dart';

/// Compact 4px archival badge rendered on top-right of book covers.
class BookSourceBadge extends StatelessWidget {
  const BookSourceBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: (isDark ? ArchiveDesign.darkRaised : ArchiveDesign.milk)
            .withValues(alpha: 0.90),
        borderRadius: const BorderRadius.all(
          Radius.circular(ArchiveDesign.coverRadius),
        ),
        border: Border.all(
          color: ArchiveDesign.borderColor(context),
          width: 0.7,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ArchiveDesign.codeStyle(context).copyWith(
          fontSize: 8.0,
          letterSpacing: 0.7,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Editorial book cover widget supporting network images, local paths, and a typographic archive fallback.
class BookAssetScope extends InheritedNotifier<BookAssetCache> {
  const BookAssetScope(
      {required BookAssetCache cache, required super.child, super.key})
      : super(notifier: cache);
  static BookAssetCache? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BookAssetScope>()?.notifier;
}

class BookCoverImage extends StatelessWidget {
  final bool allowNetwork;
  const BookCoverImage({
    this.allowNetwork = true,
    super.key,
    required this.book,
    this.borderRadius = const BorderRadius.all(
      Radius.circular(ArchiveDesign.coverRadius),
    ),
  });

  final Audiobook book;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final assets = BookAssetScope.of(context);
    final disk = assets?.coverPath(book);
    if (assets != null &&
        assets.available &&
        allowNetwork &&
        !assets.offline() &&
        book.coverUrl.startsWith('http')) {
      unawaited(assets.ensureCover(book));
    }
    final cover = disk ?? book.coverUrl.trim();
    final isNetwork =
        cover.startsWith('http://') || cover.startsWith('https://');
    final isLocal = cover.isNotEmpty && !isNetwork;

    Widget inner;
    if (isNetwork &&
        allowNetwork &&
        assets?.available != true &&
        assets?.offline() != true) {
      inner = Image.network(
        cover,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _FallbackCover(book: book),
      );
    } else if (isLocal) {
      inner = Image.file(
        File(cover),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _FallbackCover(book: book),
      );
    } else {
      inner = _FallbackCover(book: book);
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
        border: Border.all(
          color: colorScheme.onSurface.withValues(alpha: 0.11),
          width: 0.7,
        ),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            inner,
            // Book spine crease highlight on the left edge.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 7,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.28),
                      Colors.black.withValues(alpha: 0.09),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            // Thin paper fore-edge highlight on the right edge.
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 2.5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white.withValues(alpha: 0.32),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FallbackCover extends StatelessWidget {
  const _FallbackCover({required this.book});

  final Audiobook book;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = book.title.trim();
    final glyph = title.isEmpty ? '书' : title.characters.first.toUpperCase();
    const inks = [
      Color(0xff285774),
      Color(0xff79472c),
      Color(0xff4b4877),
      Color(0xff236152),
      Color(0xff7a4057),
      Color(0xff545831),
    ];
    final seed = title.codeUnits.fold(0, (h, c) => (h * 31 + c) & 0xffff);
    final tone = inks[seed % inks.length];
    final dark = colorScheme.brightness == Brightness.dark;
    final ink = dark ? Color.lerp(tone, Colors.white, .78)! : tone;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(colorScheme.surface, tone, dark ? .32 : .08)!,
            Color.lerp(colorScheme.surface, tone, dark ? .68 : .30)!,
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact =
              constraints.maxHeight < 76 || constraints.maxWidth < 64;
          if (isCompact) {
            return Center(
              child: Text(
                glyph,
                style: TextStyle(
                  fontSize: (constraints.maxHeight * 0.42).clamp(14.0, 22.0),
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            );
          }

          return Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: ink.withValues(alpha: 0.25),
                        width: 0.8,
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: (constraints.maxWidth - 20).clamp(48.0, 220.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            glyph,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color:
                                  colorScheme.onSurface.withValues(alpha: 0.82),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Minimalist frameless archival grid tile with tactile jelly-press feedback.
class BookCoverGridTile extends StatelessWidget {
  const BookCoverGridTile({
    super.key,
    required this.book,
    required this.onTap,
    this.coverAction,
    this.sourceLabel,
  });

  final Audiobook book;
  final VoidCallback onTap;
  final Widget? coverAction;
  final String? sourceLabel;

  @override
  Widget build(BuildContext context) {
    return JellyTapSurface(
      onTap: onTap,
      borderRadius: const BorderRadius.all(
        Radius.circular(ArchiveDesign.coverRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 0.72,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BookCoverImage(book: book),
                  if (coverAction != null)
                    Positioned(bottom: 0, right: 0, child: coverAction!),
                  if (sourceLabel != null && sourceLabel!.isNotEmpty)
                    Positioned(
                      top: 4,
                      right: 4,
                      left: 4,
                      child: Align(
                          alignment: Alignment.topRight,
                          child: BookSourceBadge(label: sourceLabel!)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              height: 1.25,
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
    );
  }
}

/// Archive-styled list tile displaying an audiobook cover alongside metadata.
class BookCoverListTile extends StatelessWidget {
  const BookCoverListTile({
    super.key,
    required this.book,
    required this.onTap,
    this.leading,
    this.trailing,
  });

  final Audiobook book;
  final VoidCallback onTap;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (book.narrator.isNotEmpty)
        '播讲 · ${book.narrator}'
      else if (book.author.isNotEmpty)
        book.author,
      if (book.totalChapters > 0) '${book.totalChapters} 集',
    ].join('   ·   ');
    return JellyTapSurface(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(
                    width: .65,
                    color: Theme.of(context)
                        .colorScheme
                        .outlineVariant
                        .withValues(alpha: .55)))),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 10)],
              SizedBox(
                  width: 56, height: 76, child: BookCoverImage(book: book)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption(context))
                    ],
                    if (book.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        book.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.mutedBody(context)
                            .copyWith(fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
