import 'package:echo_shelf/core/models/quality_formatter.dart';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QualityDisplayFormatter', () {
    test('normalizes 3-tier options into 低/中/高 and clean format labels', () {
      const options = [
        SourceQualityOption(
          id: 'standard',
          label: '标准音质 (48kbps M4A · 无加密直链/可离线保存)',
          paramValue: '1',
          format: 'm4a',
          bitrateKbps: 48,
          requiresVip: false,
          isDefault: true,
        ),
        SourceQualityOption(
          id: 'high',
          label: '高品质 (≈128kbps · QMC2 加密流，解密后为标准格式)',
          paramValue: '2',
          format: 'mgg',
          bitrateKbps: 128,
          requiresVip: true,
          requiresDecryption: true,
        ),
        SourceQualityOption(
          id: 'super',
          label: '超高品质 (≈320kbps · QMC2 加密流，解密后为标准格式)',
          paramValue: '3',
          format: 'mgg',
          bitrateKbps: 320,
          requiresVip: true,
          requiresDecryption: true,
        ),
      ];

      final formatted = QualityDisplayFormatter.formatAll(options);
      expect(formatted, hasLength(3));
      expect(formatted[0].tierLabel, '低');
      expect(formatted[0].formatLabel, 'MP3');
      expect(formatted[0].requiresVip, isFalse);

      expect(formatted[1].tierLabel, '中');
      expect(formatted[1].formatLabel, 'MP3');
      expect(formatted[1].requiresVip, isTrue);

      expect(formatted[2].tierLabel, '高');
      expect(formatted[2].formatLabel, 'FLAC');
      expect(formatted[2].requiresVip, isTrue);
    });

    test('normalizes 2-tier, 4-tier, and container formats', () {
      expect(QualityDisplayFormatter.normalizeFormat('mflac'), 'FLAC');
      expect(QualityDisplayFormatter.normalizeFormat('mmp4'), 'MP3');
      expect(QualityDisplayFormatter.normalizeFormat('.mp3'), 'MP3');
      expect(
        QualityDisplayFormatter.normalizeFormat(
          '',
          fallbackFormat: 'ogg',
          isHighTier: true,
        ),
        'FLAC',
      );

      final twoTier = QualityDisplayFormatter.formatAll(const [
        SourceQualityOption(
          id: 'low',
          label: 'Low',
          paramValue: '1',
          format: 'mp3',
        ),
        SourceQualityOption(
          id: 'high',
          label: 'High',
          paramValue: '2',
          format: 'flac',
        ),
      ]);
      expect(twoTier.map((e) => e.tierLabel).toList(), ['低', '高']);
      expect(twoTier.map((e) => e.formatLabel).toList(), ['MP3', 'FLAC']);
    });

    test('extracts Cookie header from raw string, headers, and curl', () {
      expect(
        QualityDisplayFormatter.extractCookieFromText('uid=1; token=abc'),
        'uid=1; token=abc',
      );
      expect(
        QualityDisplayFormatter.extractCookieFromText(
          'Host: m.lrts.me\nCookie: uid=2; tk=xyz\nAccept: */*',
        ),
        'uid=2; tk=xyz',
      );
      expect(
        QualityDisplayFormatter.extractCookieFromText(
          "curl 'https://m.lrts.me/ajax/getUserInfo' -H 'Cookie: a=1; b=2'",
        ),
        'a=1; b=2',
      );
      expect(
        QualityDisplayFormatter.extractCookieFromText(
          'curl https://m.lrts.me -b "c=3; d=4"',
        ),
        'c=3; d=4',
      );
    });

    test('formats user info timestamps and labels in Chinese', () {
      final futureMs =
          DateTime(2030, 5, 18).millisecondsSinceEpoch.toString();
      final pastMs = DateTime(2020, 1, 1).millisecondsSinceEpoch.toString();

      final active = QualityDisplayFormatter.formatUserInfoEntries(
        {
          'nickname': '测试用户',
          'userId': '9527',
          'vipExpireMs': futureMs,
          'feeType': '1',
        },
        now: DateTime(2026, 12, 14),
      );

      expect(
        active.map((e) => '${e.label}:${e.value}').toList(),
        ['昵称:测试用户', '账号 ID:9527', 'VIP 到期:2030-05-18', '会员类型:VIP 会员'],
      );

      final expired = QualityDisplayFormatter.formatUserInfoEntries(
        {'vipExpireMs': pastMs},
        now: DateTime(2026, 12, 14),
      );
      expect(expired.single.value, '未开通 / 已过期');
    });
  });
}
