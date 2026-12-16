import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app/app_controller.dart';
import '../../core/theme/archive_design.dart';

class LocalBooksPage extends StatefulWidget {
  const LocalBooksPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<LocalBooksPage> createState() => _LocalBooksPageState();
}

class _LocalBooksPageState extends State<LocalBooksPage> {
  bool _importing = false;

  Future<void> _import() async {
    setState(() => _importing = true);
    try {
      final count = await widget.controller.pickAndImportLocalFolder();
      if (!mounted || count == null) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(count == 0 ? '未发现新书' : '已导入 $count 本到书架'),
      ));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error is StateError ? error.message : '无法读取所选文件夹'),
        ));
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _remove(String folder) async {
    final remove = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              scrollable: true,
              title: const Text('移除文件夹？'),
              content: Text('将停止扫描“${p.basename(folder)}”，手机里的音频文件会保留。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text('移除',
                        style:
                            TextStyle(color: Theme.of(ctx).colorScheme.error))),
              ],
            ));
    if (mounted && remove == true) {
      await widget.controller.removeLocalFolder(folder);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('本地有声书')),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final folders = widget.controller.localFolders;
                return ListView(padding: const EdgeInsets.all(20), children: [
                  FilledButton.icon(
                      onPressed: _importing ? null : _import,
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50)),
                      icon: _importing
                          ? const CupertinoActivityIndicator()
                          : const Icon(CupertinoIcons.folder_badge_plus),
                      label: Text(_importing ? '正在导入' : '添加文件夹')),
                  const SizedBox(height: 20),
                  if (folders.isEmpty)
                    const Text('选择存放有声书的文件夹，导入后就能在书架上收听。')
                  else ...[
                    const ArchiveSectionHeader(title: '已添加的文件夹'),
                    const SizedBox(height: 10),
                    ArchivePanel(
                        child: Column(children: [
                      for (final folder in folders) ...[
                        if (folder != folders.first)
                          const ArchiveRule(indent: 16),
                        ListTile(
                          title: Text(p.basename(folder)),
                          subtitle: Text(folder),
                          trailing: IconButton(
                            tooltip: '移除目录',
                            icon: const Icon(CupertinoIcons.minus_circle),
                            onPressed:
                                _importing ? null : () => _remove(folder),
                          ),
                        ),
                      ]
                    ])),
                  ],
                ]);
              }),
        ))),
      );
}
