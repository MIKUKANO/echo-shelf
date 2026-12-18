import 'package:flutter/material.dart';
import '../../core/models/audiobook.dart';
import '../../core/theme/book_cover_card.dart';

/// Flow by rows rather than a fixed grid height so larger type can wrap.
class DiscoveryBooks extends StatelessWidget {
  const DiscoveryBooks(
      {super.key,
      required this.books,
      required this.ranked,
      required this.coverAction,
      required this.onOpen});
  final List<Audiobook> books;
  final bool ranked;
  final ValueChanged<Audiobook> onOpen;
  final Widget Function(Audiobook, bool) coverAction;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(builder: (context, constraints) {
      final width = constraints.crossAxisExtent;
      final large = MediaQuery.textScalerOf(context).scale(14) > 19;
      final columns =
          ranked ? 3 : (width / (large ? 125 : 92)).floor().clamp(2, 6);
      final featured =
          ranked ? (books.length >= 3 && !large ? 3 : 0) : books.length;
      final rows = (featured / columns).ceil();
      return SliverList.builder(
          itemCount: rows + books.length - featured,
          itemBuilder: (context, i) {
            if (i >= rows) {
              final index = i - rows + featured;
              final book = books[index];
              return BookCoverListTile(
                  book: book,
                  trailing: coverAction(book, true),
                  onTap: () => onOpen(book),
                  leading: RankNumber(index + 1));
            }
            return Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var col = 0; col < columns; col++) ...[
                        if (col > 0) const SizedBox(width: 14),
                        Expanded(
                            child: col + i * columns >= featured
                                ? const SizedBox.shrink()
                                : _Cover(
                                    book: books[col + i * columns],
                                    rank: ranked ? col + 1 : null,
                                    coverAction: coverAction,
                                    onOpen: onOpen)),
                      ],
                    ]));
          });
    });
  }
}

class RankNumber extends StatelessWidget {
  const RankNumber(this.rank, {super.key});
  final int rank;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Text(rank.toString().padLeft(2, '0'),
        semanticsLabel: '第 $rank 名',
        style: TextStyle(
            fontSize: 14,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: rank <= 3 ? FontWeight.w600 : FontWeight.w400,
            color: rank <= 3 ? colors.onSurface : colors.onSurfaceVariant));
  }
}

class _Cover extends StatelessWidget {
  const _Cover(
      {required this.book,
      required this.rank,
      required this.coverAction,
      required this.onOpen});
  final Audiobook book;
  final int? rank;
  final ValueChanged<Audiobook> onOpen;
  final Widget Function(Audiobook, bool) coverAction;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byline = book.narrator.isNotEmpty ? book.narrator : book.author;
    return Semantics(
        button: true,
        child: InkWell(
            onTap: () => onOpen(book),
            borderRadius: BorderRadius.circular(9),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AspectRatio(
                  aspectRatio: .79,
                  child: Stack(fit: StackFit.expand, children: [
                    BookCoverImage(book: book),
                    Positioned(
                        right: 0, bottom: 0, child: coverAction(book, false)),
                    if (rank != null)
                      Positioned(
                          left: 0,
                          top: 0,
                          child: Container(
                              decoration: BoxDecoration(
                                  color: const [
                                    Color(0xffad5626),
                                    Color(0xff476581),
                                    Color(0xff866148)
                                  ][rank! - 1],
                                  borderRadius: const BorderRadius.only(
                                      topLeft: Radius.circular(7),
                                      bottomRight: Radius.circular(9))),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 3),
                              child: Text('0$rank',
                                  semanticsLabel: '第 $rank 名',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontStyle: FontStyle.italic,
                                      fontSize: 14)))),
                  ])),
              const SizedBox(height: 9),
              Text(book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600)),
              if (byline.isNotEmpty || book.totalChapters > 0) ...[
                const SizedBox(height: 3),
                Text(byline.isEmpty ? '共 ${book.totalChapters} 集' : byline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ])));
  }
}
