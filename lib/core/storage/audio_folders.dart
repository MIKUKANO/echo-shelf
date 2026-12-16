import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class AudioFolders {
  const AudioFolders();
  static const _channel = MethodChannel('com.echoshelf.echo_shelf/folders');
  static const downloads = 'content://media/external/downloads';
  static const pickerHelp = '请在“文档”里新建或选择子文件夹，点“使用此文件夹”并允许。存储根目录和“下载”根目录可能不可选。';
  static bool document(String? path) => path?.startsWith('content://') == true;
  static String label(String? path) {
    if (path == null || path.isEmpty) return '应用专用目录';
    if (path == downloads) return '下载 / 听屿缓存';
    if (!document(path)) return path;
    final segments = Uri.tryParse(path)?.pathSegments;
    if (segments == null || segments.isEmpty) return '已授权文件夹';
    return segments.last
        .replaceFirst('primary:', '手机存储 / ')
        .replaceFirst('Download/', '下载 / ')
        .replaceFirst('Documents/', '文档 / ');
  }

  static Future<int> sdk() async =>
      Platform.isAndroid ? await _channel.invokeMethod<int>('sdk') ?? 0 : 0;

  static Future<bool> notifications({bool request = false}) async {
    if (await sdk() < 33) return true;
    final value = request
        ? await Permission.notification.request()
        : await Permission.notification.status;
    return value.isGranted;
  }

  static Future<bool> readLocalAudio() async {
    if (!Platform.isAndroid) return true;
    final permission =
        await sdk() >= 33 ? Permission.audio : Permission.storage;
    return (await permission.request()).isGranted;
  }

  Future<String?> pick() => _channel.invokeMethod<String>('pick');
  Future<void> check(String tree) =>
      _channel.invokeMethod<void>('check', {'tree': tree});
  Future<String> store(
      String tree, String source, String folder, String name, int size) async {
    final uri = await _channel.invokeMethod<String>('store', {
      'tree': tree,
      'source': source,
      'folder': folder,
      'name': name,
      'size': size
    });
    if (!document(uri)) throw StateError('未能保存音频');
    return uri!;
  }

  Future<void> restore(String source, String target, int size) =>
      _channel.invokeMethod<void>(
          'restore', {'source': source, 'target': target, 'size': size});
  Future<void> remove(String source) async {
    if (document(source)) {
      await _channel.invokeMethod<void>('delete', {'source': source});
    } else {
      final file = File(source);
      if (await file.exists()) await file.delete();
    }
  }
}
