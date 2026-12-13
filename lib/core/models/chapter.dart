/// Immutable audio chapter model with optional per-stream HTTP headers.
class AudioChapter {
  const AudioChapter({
    required this.id,
    required this.bookId,
    required this.title,
    required this.index,
    this.streamUrl = '',
    this.durationMs = 0,
    this.requiresAuth = false,
    this.headers = const {},
  });

  final String id;
  final String bookId;
  final String title;
  final int index;
  final String streamUrl;
  final int durationMs;
  final bool requiresAuth;
  final Map<String, String> headers;

  factory AudioChapter.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    return AudioChapter(
      id: (json['id'] ?? '').toString(),
      bookId: (json['bookId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      index: (json['index'] as num?)?.toInt() ?? 0,
      streamUrl: (json['streamUrl'] ?? '').toString(),
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      requiresAuth: json['requiresAuth'] == true,
      headers: rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'bookId': bookId,
      'title': title,
      'index': index,
      'streamUrl': streamUrl,
      'durationMs': durationMs,
      'requiresAuth': requiresAuth,
      'headers': headers,
    };
  }
}
