import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app/app_controller.dart';
import '../../core/player/player_controller.dart';
import '../../core/storage/audio_folders.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/tingyu_mark.dart';

enum ListeningSection { firstRun, storage, playback }

class ListeningSetup extends StatefulWidget {
  const ListeningSetup(
      {super.key, required this.controller, required this.section});
  final AppController controller;
  final ListeningSection section;
  bool get firstRun => section == ListeningSection.firstRun;
  @override
  State<ListeningSetup> createState() => _ListeningSetupState();
}

class _ListeningSetupState extends State<ListeningSetup>
    with WidgetsBindingObserver {
  bool _busy = false, _hasNotification = true, _showNotification = false;
  bool _supportsDownloads = false;
  String? _storageMessage;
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
      if (mounted) setState(() => _supportsDownloads = sdk >= 29);
      if (widget.section == ListeningSection.storage) return;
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

  Future<void> _choose({bool pick = true, String? location}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _storageMessage = null;
    });
    try {
      final c = widget.controller;
      final path = pick ? await c.chooseCacheLocation() : location;
      if (!mounted) return;
      if (pick && path == null) {
        setState(() => _storageMessage = '未选择文件夹，已保留原位置。');
        return;
      }
      // Commit as soon as Android returns the grant. Back must not discard it.
      await c.setCustomCacheDir(path);
      if (mounted) {
        setState(() {
          _folder = c.customCacheDir;
          _storageMessage = '已保存 · ${c.storageLabel}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _storageMessage = e is PlatformException
            ? e.message ?? '请选择可读写的文件夹'
            : '无法保存，请检查存储空间或更换目录');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.controller.completeSetup();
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
    final custom = _folder != null && _folder != AudioFolders.downloads;
    Widget check(bool active) => Icon(
        active
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked_rounded,
        color: active ? primary : Theme.of(context).colorScheme.outline);
    return Scaffold(
        appBar: widget.firstRun
            ? null
            : AppBar(
                title: Text(widget.section == ListeningSection.storage
                    ? '缓存位置'
                    : '播放设置')),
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
                          if (widget.section == ListeningSection.playback)
                            _SeekPreferences(player: widget.controller.player),
                          if (widget.section != ListeningSection.playback) ...[
                            if (widget.firstRun) ...[
                              const ArchiveSectionHeader(title: '缓存位置'),
                              const SizedBox(height: 12),
                            ],
                            ArchivePanel(
                                child: Column(children: [
                              ListTile(
                                  leading: const Icon(
                                      CupertinoIcons.device_phone_portrait),
                                  title: const Text('应用专用目录'),
                                  trailing: check(_folder == null),
                                  subtitle: const Text('卸载听屿时会一并清除。'),
                                  onTap: _busy
                                      ? null
                                      : () => _choose(pick: false)),
                              const ArchiveRule(),
                              ListTile(
                                  leading: const Icon(CupertinoIcons.folder),
                                  title: const Text('自选文件夹'),
                                  trailing: check(custom),
                                  subtitle: custom
                                      ? Text(AudioFolders.label(_folder),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis)
                                      : const Text(AudioFolders.pickerHelp),
                                  onTap: _busy ? null : () => _choose()),
                              if (_supportsDownloads) ...[
                                const ArchiveRule(),
                                ListTile(
                                    leading: const Icon(
                                        CupertinoIcons.arrow_down_circle),
                                    title: const Text('下载 / 听屿缓存'),
                                    subtitle: const Text('无需授权，可在下载目录中查看。'),
                                    trailing: check(
                                        _folder == AudioFolders.downloads),
                                    onTap: _busy
                                        ? null
                                        : () => _choose(
                                            pick: false,
                                            location: AudioFolders.downloads)),
                              ],
                            ])),
                            if (_storageMessage != null)
                              Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Semantics(
                                      liveRegion: true,
                                      child: Text(_storageMessage!))),
                            if (!widget.firstRun &&
                                widget
                                    .controller.downloads.allRecords.isNotEmpty)
                              const Padding(
                                  padding: EdgeInsets.only(top: 12),
                                  child: Text(
                                      '新下载的章节会保存到这里。要迁移已有缓存，请到「离线缓存」点「整理到当前目录」。')),
                          ],
                          if (Platform.isAndroid &&
                              widget.section != ListeningSection.storage) ...[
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
                                  title: Text('后台运行权限'),
                                  subtitle: Text('锁屏后播放中断？在电池设置中允许后台运行。'),
                                  trailing: Icon(CupertinoIcons.arrow_up_right,
                                      size: 17),
                                  onTap: openAppSettings),
                            ])),
                          ],
                          if (widget.firstRun) ...[
                            const SizedBox(height: 36),
                            FilledButton(
                                onPressed: _busy ? null : _save,
                                style: FilledButton.styleFrom(
                                    minimumSize: const Size.fromHeight(52)),
                                child: _busy
                                    ? const CupertinoActivityIndicator()
                                    : const Text('开始听书')),
                          ],
                        ])))));
  }
}

class _SeekPreferences extends StatelessWidget {
  const _SeekPreferences({required this.player});
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    Widget options(String title, int selected, ValueChanged<int> change) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ArchiveSectionHeader(title: title),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final seconds in PlayerController.seekStepPresets)
              ChoiceChip(
                label: Text('$seconds 秒'),
                selected: seconds == selected,
                showCheckmark: false,
                onSelected: (_) => change(seconds),
              ),
          ]),
        ]);

    return ListenableBuilder(
        listenable: player,
        builder: (context, _) =>
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              options('每次快退', player.rewindSeconds,
                  (seconds) => player.setSeekSteps(rewindSec: seconds)),
              const SizedBox(height: 20),
              options('每次快进', player.forwardSeconds,
                  (seconds) => player.setSeekSteps(forwardSec: seconds)),
              const SizedBox(height: 24),
              const ArchiveSectionHeader(title: '来电与音频中断'),
              SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('中断结束后继续播放'),
                  subtitle: const Text('仅恢复中断前正在播放的内容。耳机断开后保持暂停。'),
                  value: player.resumeEnabled,
                  onChanged: (v) => player.configureInterruptions(
                      resume: v, rewind: player.rewindEnabled)),
              SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('长时间中断后回听'),
                  subtitle: const Text('中断满 1 分钟，自动续播时回听 3 秒。'),
                  value: player.rewindEnabled,
                  onChanged: player.resumeEnabled
                      ? (v) =>
                          player.configureInterruptions(resume: true, rewind: v)
                      : null),
            ]));
  }
}
