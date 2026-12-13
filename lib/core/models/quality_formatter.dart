import 'source_manifest.dart';

/// Normalized audio quality option presented as concise tier (`低`/`中`/`高`) and container format (`M4A`/`OGG`/`FLAC`).
class FormattedQuality {
  const FormattedQuality({
    required this.option,
    required this.tierLabel,
    required this.formatLabel,
    required this.requiresVip,
  });

  final SourceQualityOption option;
  final String tierLabel;
  final String formatLabel;
  final bool requiresVip;
}

/// Converts verbose manifest quality metadata, pasted cookies, and user info fields
/// into clean user-facing labels.
abstract final class QualityDisplayFormatter {
  static List<FormattedQuality> formatAll(
    List<SourceQualityOption> options, {
    String fallbackFormat = '',
  }) {
    if (options.isEmpty) return const [];

    final count = options.length;
    final tiers = _tierLabelsForCount(count);

    // Map rank order by bitrate (when provided) or preserve declared ascending order.
    final indices = List<int>.generate(count, (i) => i);
    final hasBitrates = options.every((o) => o.bitrateKbps > 0);
    if (hasBitrates && count > 1) {
      indices.sort(
        (a, b) => options[a].bitrateKbps.compareTo(options[b].bitrateKbps),
      );
    }

    final rankByOriginalIndex = <int, int>{};
    for (var rank = 0; rank < indices.length; rank++) {
      rankByOriginalIndex[indices[rank]] = rank;
    }

    return List<FormattedQuality>.generate(count, (i) {
      final option = options[i];
      final rank = rankByOriginalIndex[i] ?? i;
      return FormattedQuality(
        option: option,
        tierLabel: tiers[rank],
        formatLabel: normalizeFormat(
          option.format,
          fallbackFormat: fallbackFormat,
          isHighTier: (count >= 3 && rank >= 2) ||
              (count == 2 && rank == 1) ||
              option.bitrateKbps >= 256,
        ),
        requiresVip: option.requiresVip,
      );
    });
  }

  static List<String> _tierLabelsForCount(int count) {
    return switch (count) {
      1 => const ['标准'],
      2 => const ['低', '高'],
      3 => const ['低', '中', '高'],
      4 => const ['低', '中', '高', '无损'],
      _ => [
          '低',
          '中',
          '高',
          for (var i = 3; i < count - 1; i++) '超清',
          '无损',
        ],
    };
  }

  /// Normalizes container extensions into common playback format labels (`MP3` / `FLAC`).
  static String normalizeFormat(
    String rawFormat, {
    String fallbackFormat = '',
    bool isHighTier = false,
  }) {
    final cleaned = rawFormat.trim().toLowerCase().replaceFirst('.', '');
    if (cleaned == 'flac' ||
        cleaned == 'mflac' ||
        cleaned == 'alac' ||
        cleaned == 'ape') {
      return 'FLAC';
    }
    if (cleaned == 'wav') {
      return 'WAV';
    }
    if (cleaned == 'mp3') {
      return 'MP3';
    }
    if (cleaned == 'mgg' && isHighTier) {
      return 'FLAC';
    }
    if (cleaned == 'm4a' ||
        cleaned == 'aac' ||
        cleaned == 'mmp4' ||
        cleaned == 'mp4' ||
        cleaned == 'ogg' ||
        cleaned == 'oga' ||
        cleaned == 'mgg' ||
        cleaned == 'opus') {
      return isHighTier && cleaned != 'm4a' && cleaned != 'aac'
          ? 'FLAC'
          : 'MP3';
    }
    if (cleaned.isNotEmpty) {
      return isHighTier ? 'FLAC' : cleaned.toUpperCase();
    }

    final fallback = fallbackFormat.trim().toLowerCase().replaceFirst('.', '');
    if (fallback.isNotEmpty) {
      return normalizeFormat(fallback, isHighTier: isHighTier);
    }
    return isHighTier ? 'FLAC' : 'MP3';
  }

  /// Extracts a clean HTTP `Cookie` value from raw cookies, `Cookie:` headers, or `curl` snippets.
  static String extractCookieFromText(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';

    // 1. Check `-b '...'` / `--cookie "..."` / `-H 'Cookie: ...'` inside curl commands.
    final curlHeaderMatch = RegExp(
      r'''(?:-H|--header)\s+['"]Cookie:\s*([^'"]+)['"]''',
      caseSensitive: false,
    ).firstMatch(text);
    if (curlHeaderMatch != null) {
      return _cleanCookieValue(curlHeaderMatch.group(1) ?? '');
    }

    final curlCookieFlag = RegExp(
      r'''(?:^|\s)(?:-b|--cookie)\s+(['"])(.+?)\1''',
      caseSensitive: false,
    ).firstMatch(text);
    if (curlCookieFlag != null) {
      return _cleanCookieValue(curlCookieFlag.group(2) ?? '');
    }

    // 2. Check multi-line header dump (`Cookie: ...`).
    for (final line in text.split(RegExp(r'[\r\n]+'))) {
      final trimmedLine = line.trim();
      final prefixMatch =
          RegExp(r'^cookie\s*:\s*(.+)$', caseSensitive: false)
              .firstMatch(trimmedLine);
      if (prefixMatch != null) {
        return _cleanCookieValue(prefixMatch.group(1) ?? '');
      }
    }

    // 3. Fallback: collapse newlines and strip surrounding quotes.
    text = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
    return _cleanCookieValue(text);
  }

  static String _cleanCookieValue(String raw) {
    var cleaned = raw.trim();
    if ((cleaned.startsWith('"') && cleaned.endsWith('"')) ||
        (cleaned.startsWith("'") && cleaned.endsWith("'"))) {
      if (cleaned.length >= 2) {
        cleaned = cleaned.substring(1, cleaned.length - 1).trim();
      }
    }
    return cleaned;
  }

  /// Maps raw source user-info keys and timestamps into readable Chinese pairs.
  static List<({String label, String value})> formatUserInfoEntries(
    Map<String, String> info, {
    DateTime? now,
  }) {
    if (info.isEmpty) return const [];
    final current = now ?? DateTime.now();
    final result = <({String label, String value})>[];

    for (final entry in info.entries) {
      final key = entry.key.trim();
      final val = entry.value.trim();
      if (val.isEmpty) continue;

      switch (key) {
        case 'nickname':
          result.add((label: '昵称', value: val));
          break;
        case 'userId':
          result.add((label: '账号 ID', value: val));
          break;
        case 'vipExpireMs':
          final ms = int.tryParse(val);
          if (ms != null && ms > 1000000000000) {
            final expireDate = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
            if (expireDate.isAfter(current)) {
              final formatted =
                  '${expireDate.year}-${expireDate.month.toString().padLeft(2, '0')}-${expireDate.day.toString().padLeft(2, '0')}';
              result.add((label: 'VIP 到期', value: formatted));
            } else {
              result.add((label: 'VIP 到期', value: '未开通 / 已过期'));
            }
          } else {
            result.add((label: 'VIP 到期', value: '未开通 / 已过期'));
          }
          break;
        case 'feeType':
          final numeric = int.tryParse(val);
          final labelVal = switch (numeric) {
            0 => '普通账号',
            1 || 2 => 'VIP 会员',
            _ => val,
          };
          result.add((label: '会员类型', value: labelVal));
          break;
        default:
          result.add((label: key, value: val));
      }
    }

    return result;
  }
}
