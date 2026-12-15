import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app/app_controller.dart';
import '../../core/storage/audio_folders.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/tingyu_mark.dart';

class ListeningSetup extends StatefulWidget {
  const ListeningSetup(
      {super.key, required this.controller, this.firstRun = false});
  final AppController controller;
  final bool firstRun;
  @override
  State<ListeningSetup> createState() => _ListeningSetupState();
}

class _ListeningSetupState extends State<ListeningSetup>
    with WidgetsBindingObserver {
  bool _busy = false, _hasNotification = true, _showNotification = false;
  late String? _folder = widget.controller.customCacheDir;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!Platform.isAndroid) return;
    try {
      final sdk = await AudioFolders.sdk();
      final allowed = await AudioFolders.notifications();
      if (mounted) {
        setState(() {
          _showNotification = sdk >= 33;
          _hasNotification = allowed;
        });
      }
    } on PlatformException {
      if (mounted) _notify('无法获取权限状态');
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _allowNotifications() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_hasNotification ||
          await Permission.notification.isPermanentlyDenied) {
        if (!await openAppSettings() && mounted) _notify('请在系统设置中打开听屿的通知权限');
      } else {
        final enabled = await AudioFolders.notifications(request: true);
        if (!mounted) return;
        setState(() => _hasNotification = enabled);
        if (!enabled) _notify('通知未开启，仍可继续听书');
      }
    } on PlatformException {
      if (mounted) _notify('请在系统设置中管理通知权限');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await widget.controller.chooseCacheLocation();
      if (path != null && mounted) setState(() => _folder = path);
    } catch (e) {
      if (mounted) {
        _notify(
            e is PlatformException ? e.message ?? '请选择可读写的文件夹' : '无法选择文件夹，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final c = widget.controller;
      if (_folder != c.customCacheDir ||
          _folder != null ||
          c.storageNotice != null) {
        await c.setCustomCacheDir(_folder);
      }
      if (widget.firstRun) {
        await c.completeSetup();
      } else if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        _notify(e is PlatformException
            ? e.message ?? '请重新选择文件夹'
            : '保存失败，请重试或使用应用专用目录');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final custom = _folder != null;
    Widget check(bool active) => Icon(
        active
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked_rounded,
        color: active ? primary : Theme.of(context).colorScheme.outline);
    return Scaffold(
        appBar: widget.firstRun ? null : AppBar(title: const Text('存储与后台播放')),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 580),
                    child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 36),
                        children: [
                          if (widget.firstRun) ...[
                            const Align(
                                alignment: Alignment.centerLeft,
                                child: TingyuMark(size: 64)),
                            const SizedBox(height: 22),
                            Text('欢迎使用听屿',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            Text('先选好缓存位置。以后可以在「我的」里调整。',
                                style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: 28),
                          ],
                          const ArchiveSectionHeader(title: '离线音频存放位置'),
                          const SizedBox(height: 12),
                          ArchivePanel(
                              child: Column(children: [
                            ListTile(
                                leading: const Icon(
                                    CupertinoIcons.device_phone_portrait),
                                title: const Text('应用专用目录'),
                                trailing: check(!custom),
                                subtitle: const Text('无需额外授权，卸载应用时会一并清除。'),
                                onTap: _busy
                                    ? null
                                    : () => setState(() => _folder = null)),
                            const ArchiveRule(),
                            ListTile(
                                leading: const Icon(CupertinoIcons.folder),
                                title: const Text('自选文件夹'),
                                trailing: check(custom),
                                subtitle: custom
                                    ? Text(AudioFolders.label(_folder),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis)
                                    : const Text('在系统文件管理器中新建或选择一个文件夹，允许听屿读写。'),
                                onTap: _busy ? null : _choose),
                          ])),
                          if (!widget.firstRun &&
                              widget.controller.downloads.allRecords.isNotEmpty)
                            const Padding(
                                padding: EdgeInsets.only(top: 12),
                                child: Text('更改位置只影响新下载。已有缓存可在「离线缓存管理」中迁移。')),
                          if (Platform.isAndroid) ...[
                            const SizedBox(height: 28),
                            const ArchiveSectionHeader(title: '后台播放'),
                            const SizedBox(height: 12),
                            ArchivePanel(
                                child: Column(children: [
                              if (_showNotification) ...[
                                ListTile(
                                    leading: const Icon(CupertinoIcons.bell),
                                    title: const Text('播放通知'),
                                    trailing: Text(
                                        _hasNotification ? '已允许' : '去开启',
                                        style: TextStyle(color: primary)),
                                    onTap: _busy ? null : _allowNotifications),
                                const ArchiveRule(),
                              ],
                              const ListTile(
                                  leading: Icon(CupertinoIcons.battery_100),
                                  title: Text('系统后台与电池设置'),
                                  subtitle: Text('锁屏后如果播放中断，请在应用的电池设置中允许后台运行。'),
                                  trailing: Icon(CupertinoIcons.arrow_up_right,
                                      size: 17),
                                  onTap: openAppSettings),
                            ])),
                          ],
                          const SizedBox(height: 36),
                          FilledButton(
                              onPressed: _busy ? null : _save,
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(52)),
                              child: _busy
                                  ? const CupertinoActivityIndicator()
                                  : Text(widget.firstRun ? '开始听书' : '保存设置')),
                        ])))));
  }
}
