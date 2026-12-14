import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:echo_shelf/core/update/apk_update.dart';
import 'package:echo_shelf/core/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const bytes = [80, 75, 3, 4, 21, 22];
  ReleaseAsset asset(String abi, {String host = 'github.com'}) {
    final name = 'app-$abi-release.apk';
    return ReleaseAsset.fromJson({
      'name': name,
      'size': bytes.length,
      'digest': 'sha256:${sha256.convert(bytes)}',
      'browser_download_url':
          'https://$host/MIKUKANO/echo-shelf/releases/download/v1.0.0/$name'
    });
  }

  test('release selection respects each architecture and rejects wrong ABI',
      () {
    final release = AppReleaseInfo(
        tagName: 'v1',
        version: '1',
        name: 'Test',
        body: '',
        htmlUrl: '',
        assets: [asset('arm64-v8a'), asset('x86_64'), asset('armeabi-v7a')]);
    for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
      expect(release.preferredAndroidAsset(abi: abi)?.name,
          'app-$abi-release.apk');
    }
    expect(release.preferredAndroidAsset(abi: 'riscv64'), isNull);
  });
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('tingyu-update-');
  });
  tearDown(() => dir.deleteSync(recursive: true));
  ApkUpdate fixture(List<int> content,
      {int status = 200, void Function()? onCall}) {
    final task = ApkUpdate(
        client: MockClient((req) async {
          onCall?.call();
          return http.Response.bytes(content, status);
        }),
        cache: () async => dir);
    addTearDown(task.close);
    return task;
  }

  test('validates streamed bytes and checks the cached APK again on retry',
      () async {
    int calls = 0;
    final task = fixture(bytes, onCall: () => calls++);
    final apk = asset('arm64-v8a');
    final progress = <int>[];
    final file = await task.download(apk, (done, total) => progress.add(done));
    expect(progress.last, bytes.length);
    expect(await file.readAsBytes(), bytes);
    await task.download(apk, (_, __) {});
    expect(calls, 1);
    await file.writeAsBytes(bytes.reversed.toList());
    await task.download(apk, (_, __) {});
    expect(calls, 2);
    expect(await file.readAsBytes(), bytes);
  });
  test('rejects corrupted, partial and oversized data without installing',
      () async {
    for (final body in [
      bytes.reversed.toList(),
      bytes.sublist(1),
      [...bytes, 0]
    ]) {
      await expectLater(fixture(body).download(asset('arm64-v8a'), (_, __) {}),
          throwsFormatException);
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
    }
  });
  test('cancel during download never promotes the partial file', () async {
    final task = fixture(bytes);
    await expectLater(
        task.download(asset('arm64-v8a'), (_, __) => task.close()),
        throwsA(isA<HttpException>()));
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('rejects foreign URLs and HTTP errors', () async {
    await expectLater(
        fixture(bytes)
            .download(asset('x86_64', host: 'example.com'), (_, __) {}),
        throwsFormatException);
    await expectLater(
        fixture(bytes, status: 403).download(asset('x86_64'), (_, __) {}),
        throwsA(isA<HttpException>()));
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });
}
