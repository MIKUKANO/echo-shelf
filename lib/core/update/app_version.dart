/// Built-in version metadata and SemVer comparison helpers for EchoShelf.
abstract final class AppVersion {
  static const String version = '0.8.10';
  static const int buildNumber = 20;
  static const String githubOwner = 'MIKUKANO';
  static const String githubRepo = 'echo-shelf';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static const String releasesPageUrl =
      'https://github.com/$githubOwner/$githubRepo/releases';

  /// Compares two semantic version strings (ignoring leading `v`, `+build`, and `-prerelease`).
  /// Returns > 0 if [a] > [b], < 0 if [a] < [b], and 0 if equal.
  static int compareSemVer(String a, String b) {
    final partsA = _parseSegments(a);
    final partsB = _parseSegments(b);
    final maxLen =
        partsA.length > partsB.length ? partsA.length : partsB.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < partsA.length ? partsA[i] : 0;
      final vb = i < partsB.length ? partsB[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  static List<int> _parseSegments(String raw) {
    var normalized = raw.trim();
    if (normalized.startsWith('v') || normalized.startsWith('V')) {
      normalized = normalized.substring(1);
    }
    final plusIndex = normalized.indexOf('+');
    if (plusIndex >= 0) {
      normalized = normalized.substring(0, plusIndex);
    }
    final dashIndex = normalized.indexOf('-');
    if (dashIndex >= 0) {
      normalized = normalized.substring(0, dashIndex);
    }
    if (normalized.isEmpty) return const [0, 0, 0];
    return normalized
        .split('.')
        .map((seg) => int.tryParse(seg.trim()) ?? 0)
        .toList();
  }
}
