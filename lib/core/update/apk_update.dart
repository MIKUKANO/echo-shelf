import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_version.dart';
import 'update_service.dart';

class ApkUpdate {
  ApkUpdate({http.Client? client, Future<Directory> Function()? cache})
      : _client = client ?? http.Client(),
        _cache = cache ?? getTemporaryDirectory;
  final http.Client _client;
  final Future<Directory> Function() _cache;
  static const _channel = MethodChannel('com.echoshelf.echo_shelf/update');
  static const _timeout = Duration(seconds: 30);
  static String get abi => switch (Abi.current()) {
        Abi.androidArm => 'armeabi-v7a',
        Abi.androidX64 => 'x86_64',
        _ => 'arm64-v8a',
      };
  bool _cancelled = false;
  void close() {
    _cancelled = true;
    _client.close();
  }

  Future<File> download(
      ReleaseAsset asset, void Function(int, int) progress) async {
    final uri = Uri.parse(asset.downloadUrl);
    if (uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith(
            '/${AppVersion.githubOwner}/${AppVersion.githubRepo}/releases/download/') ||
        uri.pathSegments.last != asset.name ||
        !asset.name.endsWith('.apk')) {
      throw const FormatException('更新地址无效');
    }
    if (!RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(asset.digest) ||
        asset.sizeBytes <= 0 ||
        asset.sizeBytes > 512 * 1024 * 1024) {
      throw const FormatException('缺少有效的校验信息');
    }
    final dir = await Directory('${(await _cache()).path}/updates')
        .create(recursive: true);
    final apk = File('${dir.path}/release.apk');
    Future<bool> valid(File file) async =>
        await file.length() == asset.sizeBytes &&
        'sha256:${await sha256.bind(file.openRead()).first}' == asset.digest;
    if (await apk.exists() && await valid(apk)) {
      progress(asset.sizeBytes, asset.sizeBytes);
      return apk;
    }
    final part =
        File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}.part');
    try {
      final response =
          await _client.send(http.Request('GET', uri)).timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      int received = 0;
      final chunks = response.stream.timeout(_timeout).map((bytes) {
        received += bytes.length;
        if (_cancelled || received > asset.sizeBytes) {
          throw const FormatException('安装包大小不符');
        }
        progress(received, asset.sizeBytes);
        return bytes;
      });
      await chunks.pipe(part.openWrite());
      if (!await valid(part)) throw const FormatException('安装包校验失败');
      if (_cancelled) throw const HttpException('下载已取消');
      return await part.rename(apk.path);
    } finally {
      if (await part.exists()) await part.delete();
    }
  }

  Future<void> install() => _channel.invokeMethod<void>('install');
}
