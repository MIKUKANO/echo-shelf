/// Immutable audiobook metadata model shared across local and remote sources.
class Audiobook {
  const Audiobook({
    required this.id,
    required this.sourceId,
    required this.title,
    this.author = '',
    this.narrator = '',
    this.coverUrl = '',
    this.description = '',
    this.tags = const [],
    this.totalChapters = 0,
  });

  final String id;
  final String sourceId;
  final String title;
  final String author;
  final String narrator;
  final String coverUrl;
  final String description;
  final List<String> tags;
  final int totalChapters;

  factory Audiobook.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    return Audiobook(
      id: (json['id'] ?? '').toString(),
      sourceId: (json['sourceId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      narrator: (json['narrator'] ?? '').toString(),
      coverUrl: (json['coverUrl'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      tags: rawTags is List ? rawTags.map((e) => e.toString()).toList() : const [],
      totalChapters: (json['totalChapters'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'sourceId': sourceId,
      'title': title,
      'author': author,
      'narrator': narrator,
      'coverUrl': coverUrl,
      'description': description,
      'tags': tags,
      'totalChapters': totalChapters,
    };
  }
}
