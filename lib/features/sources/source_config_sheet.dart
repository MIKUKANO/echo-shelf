import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/models/quality_formatter.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/theme/glass_surface.dart';
import 'source_web_login_page.dart';

/// Opens a milky-glass bottom sheet supporting in-app login, clipboard Cookie import,
/// manual credential editing, and normalized quality tier selection.
Future<bool> showSourceConfigSheet(
  BuildContext context,
  AppController controller,
  SourceManifest manifest,
) async {
  final existing = await controller.readSourceConfig(manifest.id);
  if (!context.mounted) return false;

  final controllers = <String, TextEditingController>{
    for (final field in manifest.auth.fields)
      field.key: TextEditingController(text: existing[field.key] ?? ''),
  };
  final obscured = <String, bool>{
    for (final field in manifest.auth.fields) field.key: field.secret,
  };

  final playback = manifest.playback;
  var selectedQuality =
      (existing['_quality'] ?? playback?.defaultQuality ?? '').trim();
  if (selectedQuality.isEmpty &&
      playback != null &&
      playback.qualities.isNotEmpty) {
    selectedQuality = playback.qualities.first.id;
  }

  final formattedQualities = playback == null
      ? const <FormattedQuality>[]
      : QualityDisplayFormatter.formatAll(
          playback.qualities,
          fallbackFormat: playback.mediaFormat,
        );

  final supportsWebLogin = manifest.auth.mode == 'web_login' &&
      manifest.auth.loginUrl.trim().isNotEmpty;
  var loginMethodTab = 0; // 0: App内登录, 1: 剪贴板导入, 2: 手动凭据
  Map<String, String>? userInfo;
  String? authStatusMessage;
  var checkingAuth = false;

  Future<void> runAuthCheck(
    BuildContext modalContext,
    StateSetter setModalState, {
    Map<String, String>? overrideCreds,
  }) async {
    if (manifest.auth.checkEndpoint.isEmpty) return;
    setModalState(() {
      checkingAuth = true;
      authStatusMessage = null;
    });
    try {
      final info = overrideCreds != null
          ? await controller.verifySourceCredentials(manifest, overrideCreds)
          : await controller.checkSourceAuth(manifest);
      if (!modalContext.mounted) return;
      setModalState(() {
        userInfo = info;
        authStatusMessage = info.isEmpty ? '登录态有效' : null;
        checkingAuth = false;
      });
    } catch (err) {
      if (!modalContext.mounted) return;
      setModalState(() {
        userInfo = null;
        authStatusMessage = '校验未通过：$err';
        checkingAuth = false;
      });
    }
  }

  Future<void> launchInAppLogin(
    BuildContext modalContext,
    StateSetter setModalState, {
    required bool desktopMode,
  }) async {
    final ok = await Navigator.of(modalContext).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SourceWebLoginPage(
          controller: controller,
          manifest: manifest,
          desktopMode: desktopMode,
        ),
      ),
    );
    if (ok == true) {
      final updated = await controller.readSourceConfig(manifest.id);
      if (!modalContext.mounted) return;
      for (final entry in controllers.entries) {
        entry.value.text = updated[entry.key] ?? '';
      }
      await runAuthCheck(modalContext, setModalState);
    }
  }

  Future<void> importFromClipboard(
    BuildContext modalContext,
    StateSetter setModalState,
  ) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final rawText = data?.text ?? '';
    final extracted = QualityDisplayFormatter.extractCookieFromText(rawText);
    if (!modalContext.mounted) return;

    if (extracted.isEmpty) {
      setModalState(() {
        authStatusMessage = '剪贴板为空或未检测到 Cookie / curl 片段';
      });
      return;
    }

    final cookieController = controllers['cookie'];
    if (cookieController != null) {
      cookieController.text = extracted;
    }

    final candidate = <String, String>{
      for (final entry in controllers.entries)
        entry.key: entry.value.text.trim(),
      'cookie': extracted,
      if (selectedQuality.isNotEmpty) '_quality': selectedQuality,
    };

    if (manifest.auth.checkEndpoint.isNotEmpty) {
      await runAuthCheck(modalContext, setModalState, overrideCreds: candidate);
      if (userInfo != null || authStatusMessage == '登录态有效') {
        await controller.saveSourceConfig(manifest.id, candidate);
      }
    } else {
      await controller.saveSourceConfig(manifest.id, candidate);
      setModalState(() {
        authStatusMessage = '已从剪贴板导入并保存凭据';
      });
    }
  }

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          final colorScheme = Theme.of(context).colorScheme;
          final methodLabels = _localizedAuthMethods(manifest.auth.methods);
          final formattedInfo = userInfo == null
              ? const <({String label, String value})>[]
              : QualityDisplayFormatter.formatUserInfoEntries(userInfo!);

          return Padding(
            padding: EdgeInsets.only(
              top: 40,
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: GlassSurface(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
              tintOpacity: 0.96,
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: ArchiveDesign.borderColor(context),
                            borderRadius: const BorderRadius.all(
                              Radius.circular(2),
                            ),
                          ),
                        ),
                      ),
                      ArchiveMasthead(
                        title: manifest.name,
                        code: 'SOURCE CONFIG · v${manifest.version}',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        manifest.description,
                        style: AppTypography.mutedBody(context)
                            .copyWith(fontSize: 12.5),
                      ),
                      if (supportsWebLogin) ...[
                        const SizedBox(height: 16),
                        const ArchiveSectionHeader(
                          title: '账号登录',
                          code: 'AUTHENTICATION',
                        ),
                        const SizedBox(height: 10),
                        GlassSegmentedControl<int>(
                          selected: loginMethodTab,
                          onChanged: (idx) =>
                              setModalState(() => loginMethodTab = idx),
                          segments: const [
                            GlassSegment(value: 0, label: 'App 内登录'),
                            GlassSegment(value: 1, label: '剪贴板导入'),
                            GlassSegment(value: 2, label: '手动凭据'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (loginMethodTab == 0)
                          ArchivePanel(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (methodLabels.isNotEmpty) ...[
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: methodLabels
                                        .map(
                                          (m) => Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colorScheme.primary
                                                  .withValues(alpha: 0.1),
                                              borderRadius:
                                                  const BorderRadius.all(
                                                Radius.circular(
                                                  ArchiveDesign.panelRadius,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              m,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colorScheme.primary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                Text(
                                  '已开启防外部浏览器跳转保护，直接在应用内完成手机号、密码或桌面扫码授权并自动提取凭据。',
                                  style: AppTypography.caption(context),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    GlassPillButton(
                                      label: 'App 内直接登录',
                                      icon: CupertinoIcons.person_crop_circle,
                                      accent: true,
                                      onTap: () => launchInAppLogin(
                                        context,
                                        setModalState,
                                        desktopMode: false,
                                      ),
                                    ),
                                    GlassPillButton(
                                      label: '桌面扫码视图',
                                      icon: CupertinoIcons.qrcode,
                                      selected: true,
                                      onTap: () => launchInAppLogin(
                                        context,
                                        setModalState,
                                        desktopMode: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        else if (loginMethodTab == 1)
                          ArchivePanel(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '从浏览器复制 Cookie 字符串、请求头（Cookie: ...）或 curl 命令后，点击下方按钮自动提取并校验登录态。',
                                  style: AppTypography.caption(context),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    GlassPillButton(
                                      label: '从剪贴板智能导入',
                                      icon: CupertinoIcons.doc_on_clipboard,
                                      accent: true,
                                      onTap: () => importFromClipboard(
                                        context,
                                        setModalState,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                      if (manifest.auth.checkEndpoint.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            GlassPillButton(
                              label: checkingAuth ? '检测中…' : '检测登录态',
                              icon: CupertinoIcons.checkmark_shield,
                              selected: formattedInfo.isNotEmpty,
                              onTap: checkingAuth
                                  ? null
                                  : () => runAuthCheck(context, setModalState),
                            ),
                            GlassPillButton(
                              label: '退出登录',
                              icon: CupertinoIcons.square_arrow_left,
                              onTap: () async {
                                await controller.logoutSource(manifest);
                                for (final c in controllers.values) {
                                  c.clear();
                                }
                                setModalState(() {
                                  userInfo = null;
                                  authStatusMessage = '已清除本地登录凭据';
                                });
                              },
                            ),
                          ],
                        ),
                      ],
                      if (formattedInfo.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ArchivePanel(
                          color: colorScheme.primary.withValues(alpha: 0.08),
                          borderColor:
                              colorScheme.primary.withValues(alpha: 0.28),
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ACCOUNT · 当前账号状态',
                                style: ArchiveDesign.codeStyle(
                                  context,
                                  color: colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (final item in formattedInfo)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 68,
                                        child: Text(
                                          item.label,
                                          style: AppTypography.caption(context),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          item.value,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ] else if (authStatusMessage != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          authStatusMessage!,
                          style: AppTypography.caption(context).copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                      if (formattedQualities.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        const ArchiveSectionHeader(
                          title: '音频音质',
                          code: 'AUDIO QUALITY',
                        ),
                        const SizedBox(height: 10),
                        _QualityTierSelector(
                          qualities: formattedQualities,
                          selectedId: selectedQuality,
                          onSelect: (id) {
                            setModalState(() => selectedQuality = id);
                          },
                        ),
                      ],
                      if (!supportsWebLogin || loginMethodTab == 2) ...[
                        const SizedBox(height: 18),
                        if (manifest.auth.fields.isEmpty &&
                            formattedQualities.isEmpty)
                          const ArchivePanel(
                            padding: EdgeInsets.all(14),
                            child: Text('该音源无需额外配置参数即可直接使用。'),
                          )
                        else
                          for (final field in manifest.auth.fields)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: TextField(
                                controller: controllers[field.key],
                                obscureText: obscured[field.key] ?? false,
                                maxLines: field.secret ? 1 : 3,
                                minLines: 1,
                                decoration: InputDecoration(
                                  labelText: field.required
                                      ? '${field.label} *'
                                      : field.label,
                                  hintText: field.placeholder,
                                  filled: true,
                                  fillColor: ArchiveDesign.panelColor(context),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(ArchiveDesign.panelRadius),
                                    ),
                                    borderSide: BorderSide(
                                      color: ArchiveDesign.borderColor(context),
                                      width: 0.8,
                                    ),
                                  ),
                                  border: const OutlineInputBorder(
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(ArchiveDesign.panelRadius),
                                    ),
                                  ),
                                  suffixIcon: field.secret
                                      ? IconButton(
                                          onPressed: () {
                                            setModalState(() {
                                              obscured[field.key] =
                                                  !(obscured[field.key] ??
                                                      false);
                                            });
                                          },
                                          icon: Icon(
                                            (obscured[field.key] ?? false)
                                                ? CupertinoIcons.eye
                                                : CupertinoIcons.eye_slash,
                                            size: 18,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          GlassPillButton(
                            label: '取消',
                            onTap: () => Navigator.of(context).pop(false),
                          ),
                          const SizedBox(width: 8),
                          GlassPillButton(
                            label: '保存配置',
                            icon: CupertinoIcons.checkmark_alt,
                            accent: true,
                            onTap: () async {
                              final values = <String, String>{
                                for (final entry in controllers.entries)
                                  entry.key: entry.value.text.trim(),
                                if (selectedQuality.isNotEmpty)
                                  '_quality': selectedQuality,
                              };
                              await controller.saveSourceConfig(
                                manifest.id,
                                values,
                              );
                              if (context.mounted) {
                                Navigator.of(context).pop(true);
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  for (final c in controllers.values) {
    c.dispose();
  }
  return saved == true;
}

class _QualityTierSelector extends StatelessWidget {
  const _QualityTierSelector({
    required this.qualities,
    required this.selectedId,
    required this.onSelect,
  });

  final List<FormattedQuality> qualities;
  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final cards = qualities.map((item) {
      final isSelected = item.option.id == selectedId;
      return _QualityTierCard(
        quality: item,
        selected: isSelected,
        onTap: () => onSelect(item.option.id),
      );
    }).toList();

    if (cards.length <= 3) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: cards
          .map((card) => SizedBox(width: 102, child: card))
          .toList(),
    );
  }
}

class _QualityTierCard extends StatelessWidget {
  const _QualityTierCard({
    required this.quality,
    required this.selected,
    required this.onTap,
  });

  final FormattedQuality quality;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return JellyTapSurface(
      onTap: onTap,
      enableHaptic: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary.withValues(alpha: isDark ? 0.24 : 0.12)
              : ArchiveDesign.panelColor(context),
          borderRadius: const BorderRadius.all(
            Radius.circular(ArchiveDesign.panelRadius),
          ),
          border: Border.all(
            color: selected
                ? colorScheme.primary
                : ArchiveDesign.borderColor(context),
            width: selected ? 1.1 : 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  quality.tierLabel,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                if (quality.requiresVip)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.16),
                      borderRadius: const BorderRadius.all(Radius.circular(3)),
                    ),
                    child: Text(
                      'VIP',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              quality.formatLabel,
              style: ArchiveDesign.codeStyle(
                context,
                color: selected ? colorScheme.primary : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

List<String> _localizedAuthMethods(List<String> raw) {
  final labels = <String>[];
  for (final item in raw) {
    final mapped = switch (item.trim().toLowerCase()) {
      'phone_sms' => '手机短信',
      'password' => '账号密码',
      'qq' => 'QQ 网页/扫码',
      'weibo' => '微博授权',
      'xiaomi' => '小米账号',
      'wechat' => '微信登录',
      _ => item.trim(),
    };
    if (mapped.isNotEmpty && !labels.contains(mapped)) {
      labels.add(mapped);
    }
  }
  return labels;
}
