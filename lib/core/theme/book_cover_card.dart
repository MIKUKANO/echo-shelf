import 'dart:io';

import 'package:flutter/material.dart';

import '../models/audiobook.dart';
import 'app_typography.dart';
import 'archive_design.dart';

/// Editorial book cover widget supporting network images, local paths, and a typographic archive fallback.
class BookCoverImage extends StatelessWidget {
  const BookCoverImage({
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
    final cover = book.coverUrl.trim();
    final isNetwork = cover.startsWith('http://') || cover.startsWith('https://');
    final isLocal = cover.isNotEmpty && !isNetwork;

    Widget inner;
    if (isNetwork) {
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
          color: colorScheme.onSurface.withValues(alpha: 0.1),
          width: 0.7,
        ),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            inner,
            // Subtle book spine crease highlight on the left edge.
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
                      Colors.black.withValues(alpha: 0.08),
                      Colors.transparent,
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
    final glyph = title.isEmpty ? '书' : title.substring(0, 1).toUpperCase();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.primary.withValues(alpha: 0.22),
            colorScheme.primary.withValues(alpha: 0.07),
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
                  color: colorScheme.primary,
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
                        color: colorScheme.primary.withValues(alpha: 0.18),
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
                              color: colorScheme.primary,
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

/// Grid tile displaying an audiobook cover, title, and author.
class BookCoverGridTile extends StatelessWidget {
  const BookCoverGridTile({
    super.key,
    required this.book,
    required this.onTap,
  });

  final Audiobook book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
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
              child: BookCoverImage(book: book),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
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
    this.trailing,
  });

  final Audiobook book;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ArchivePanel(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(
            width: 56,
            height: 76,
            child: BookCoverImage(book: book),
          ),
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
                const SizedBox(height: 4),
                Text(
                  [
                    if (book.author.isNotEmpty) book.author,
                    if (book.totalChapters > 0) '${book.totalChapters} 章节',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption(context),
                ),
                if (book.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    book.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        AppTypography.mutedBody(context).copyWith(fontSize: 12),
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
    );
  }
}
