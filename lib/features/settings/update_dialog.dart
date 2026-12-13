import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/theme/glass_surface.dart';
import '../../core/update/app_version.dart';
import '../../core/update/update_service.dart';

/// Displays an editorial milky-glass dialog detailing an available EchoShelf GitHub Release.
Future<void> showUpdateDialog(
  BuildContext context,
  AppController controller,
  AppReleaseInfo release,
) async {
  final preferredAsset = release.preferredAndroidAsset();
  final dateLabel = release.publishedAt != null
      ? '${release.publishedAt!.toLocal().year}-'
          '${release.publishedAt!.toLocal().month.toString().padLeft(2, '0')}-'
          '${release.publishedAt!.toLocal().day.toString().padLeft(2, '0')}'
      : null;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      final notes = release.body.isNotEmpty
          ? release.body
          : '本次版本包含体验优化与稳定性修复，欢迎前往 GitHub Releases 获取安装包。';

      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: GlassSurface(
            borderRadius: const BorderRadius.all(Radius.circular(14)),
            padding: const EdgeInsets.all(20),
            tintOpacity: 0.94,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ArchiveMasthead(
                        title: '发现新版本',
                        code: 'RELEASE · v${AppVersion.version} → ${release.tagName}',
                      ),
                    ),
                    GlassIconChip(
                      icon: CupertinoIcons.xmark,
                      tooltip: '关闭',
                      onTap: () => Navigator.of(dialogContext).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ArchivePanel(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        release.name,
                        style: AppTypography.sectionTitle(dialogContext),
                      ),
                      if (dateLabel != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          '发布于 $dateLabel',
                          style: AppTypography.caption(dialogContext),
                        ),
                      ],
                      if (preferredAsset != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              CupertinoIcons.arrow_down_doc,
                              size: 14,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${preferredAsset.name}'
                                '${preferredAsset.sizeBytes > 0 ? ' (${formatByteSize(preferredAsset.sizeBytes)})' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ArchiveDesign.codeStyle(
                                  dialogContext,
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '更新说明',
                  style: ArchiveDesign.codeStyle(dialogContext),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: SingleChildScrollView(
                    child: Text(
                      notes,
                      style: AppTypography.mutedBody(dialogContext)
                          .copyWith(fontSize: 13),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    GlassPillButton(
                      label: '忽略此版本',
                      onTap: () async {
                        await controller.ignoreUpdateTag(release.tagName);
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      },
                    ),
                    GlassPillButton(
                      label: '打开发布页',
                      icon: CupertinoIcons.arrow_up_right_square,
                      onTap: () async {
                        await launchUrl(
                          Uri.parse(release.htmlUrl),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                    ),
                    GlassPillButton(
                      label: preferredAsset != null ? '下载安装包' : '前往下载',
                      icon: CupertinoIcons.cloud_download,
                      accent: true,
                      onTap: () async {
                        final targetUrl =
                            preferredAsset?.downloadUrl ?? release.htmlUrl;
                        await launchUrl(
                          Uri.parse(targetUrl),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
