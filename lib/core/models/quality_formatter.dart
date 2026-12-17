import 'source_manifest.dart';

/// Quality tier and available format metadata from the selected source.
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
    final tiers = switch (options.length) {
      2 => const ['低', '高'],
      3 => const ['低', '中', '高'],
      _ => null,
    };
    final ordered = [...options];
    final rates = options.map((o) => o.bitrateKbps).toSet();
    if (tiers != null &&
        rates.length == options.length &&
        rates.every((rate) => rate > 0)) {
      ordered.sort((a, b) => a.bitrateKbps.compareTo(b.bitrateKbps));
    }
    return List.generate(ordered.length, (index) {
      final option = ordered[index];
      final name = option.label.split(RegExp(r'[（(]')).first.trim();
      final format =
          normalizeFormat(option.format, fallbackFormat: fallbackFormat);
      final rate = option.bitrateKbps;
      final approximate =
          option.label.contains('≈') || option.requiresDecryption ? '约 ' : '';
      final details = [
        if (format.isNotEmpty) format,
        if (rate > 0) '$approximate$rate kbps',
      ];
      return FormattedQuality(
        option: option,
        tierLabel: tiers?[index] ?? (name.isEmpty ? option.id : name),
        formatLabel: details.isEmpty ? '自动识别' : details.join(' · '),
        requiresVip: option.requiresVip,
      );
    });
  }

  // Encrypted wrappers do not establish the decoded audio container.
  static String normalizeFormat(String rawFormat,
      {String fallbackFormat = ''}) {
    final value = rawFormat.trim().isEmpty ? fallbackFormat : rawFormat;
    final ext = value.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    return switch (ext) {
      'mgg' || 'mflac' || 'mmp4' || 'auto' => '',
      'oga' => 'OGG',
      _ => ext.toUpperCase(),
    };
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
      final prefixMatch = RegExp(r'^cookie\s*:\s*(.+)$', caseSensitive: false)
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
          if (ms != null && ms > 1000000000000 && ms < 8640000000000000) {
            final expireDate =
                DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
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
