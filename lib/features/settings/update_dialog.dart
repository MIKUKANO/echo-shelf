import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/update/apk_update.dart';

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
  await showDialog<void>(
      context: context,
      builder: (_) => _ReleaseDialog(controller: controller, release: release));
}

class _ReleaseDialog extends StatefulWidget {
  const _ReleaseDialog({required this.controller, required this.release});
  final AppController controller;
  final AppReleaseInfo release;
  @override
  State<_ReleaseDialog> createState() => _ReleaseDialogState();
}

class _ReleaseDialogState extends State<_ReleaseDialog> {
  late final _asset = widget.release.preferredAndroidAsset(abi: ApkUpdate.abi);
  ApkUpdate? _task;
  int _percent = 0;
  bool _ready = false;
  String? _error;
  @override
  void dispose() {
    _task?.close();
    super.dispose();
  }

  Future<void> _download() async {
    if (_task != null || _asset == null) return;
    final task = ApkUpdate();
    setState(() {
      _task = task;
      _percent = 0;
      _error = null;
    });
    try {
      await task.download(_asset, (received, total) {
        final percent = received * 100 ~/ total;
        if (mounted && _task == task && percent != _percent) {
          setState(() => _percent = percent);
        }
      });
      if (!mounted || _task != task) return;
      setState(() => _ready = true);
      await task.install();
    } on PlatformException catch (e) {
      if (mounted && _task == task) {
        setState(() => _error = e.message ?? '无法打开安装器');
      }
    } on FormatException catch (e) {
      if (mounted && _task == task) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && _task == task) {
        setState(() => _error = _ready ? '无法打开安装器' : '下载失败，请重试');
      }
    } finally {
      task.close();
      if (mounted && _task == task) setState(() => _task = null);
    }
  }

  Future<void> _openRelease() async {
    final url = Uri.parse(widget.release.htmlUrl);
    if (url.scheme != 'https' || url.host != 'github.com') return;
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) setState(() => _error = '无法打开发布页');
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final asset = _asset;
    final busy = _task != null;
    return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(14),
              padding: const EdgeInsets.all(20),
              tintOpacity: .97,
              child: SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    Row(children: [
                      Expanded(
                          child: ArchiveMasthead(
                              title: '发现新版本',
                              code:
                                  'v${AppVersion.version} → ${release.tagName}')),
                      GlassIconChip(
                          icon: CupertinoIcons.xmark,
                          tooltip: '关闭',
                          onTap: () => Navigator.pop(context))
                    ]),
                    const SizedBox(height: 18),
                    ArchiveSectionHeader(
                        title: release.name, code: '01 / RELEASE'),
                    if (asset != null)
                      Text(
                          '${ApkUpdate.abi} · ${formatByteSize(asset.sizeBytes)}',
                          style: AppTypography.caption(context)),
                    if (release.body.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: SingleChildScrollView(
                              child: Text(release.body,
                                  style: AppTypography.mutedBody(context))))
                    ],
                    const SizedBox(height: 18),
                    if (busy) ...[
                      LinearProgressIndicator(
                          value: _percent == 0 ? null : _percent / 100),
                      const SizedBox(height: 8),
                      Text(_percent == 100 ? '正在校验安装包' : '下载中  $_percent%'),
                      const SizedBox(height: 12)
                    ],
                    if (_error != null) ...[
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                      const SizedBox(height: 12)
                    ],
                    Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.end,
                        children: [
                          if (!busy)
                            GlassPillButton(
                                label: '忽略此版本',
                                onTap: () async {
                                  await widget.controller
                                      .ignoreUpdateTag(release.tagName);
                                  if (context.mounted) Navigator.pop(context);
                                }),
                          if (!busy)
                            GlassPillButton(
                                label: '打开发布页', onTap: _openRelease),
                          if (asset != null)
                            GlassPillButton(
                                label: busy
                                    ? '取消'
                                    : _ready
                                        ? '继续安装'
                                        : _error != null
                                            ? '重新下载'
                                            : '下载安装包',
                                icon: busy
                                    ? CupertinoIcons.stop
                                    : CupertinoIcons.cloud_download,
                                accent: true,
                                onTap: busy
                                    ? () {
                                        _task?.close();
                                        setState(() => _task = null);
                                      }
                                    : _download),
                        ]),
                  ])),
            )));
  }
}
