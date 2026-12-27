import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../crypto/qmc2_media.dart';
import '../../models/audiobook.dart';
import '../../models/chapter.dart';
import '../../models/listening_record.dart';
import '../../models/playback_state.dart';
import '../../models/source_manifest.dart';
import '../audio_source_provider.dart';
export '../audio_source_provider.dart' show SourceAuthExpiredException;

/// Protocol-driven generic JSON API source provider aligned with Declarative Source Spec v1.1.
class DeclarativeApiSourceProvider implements AccountLibraryProvider {
  DeclarativeApiSourceProvider({
    required SourceManifest manifest,
    required SourceCredentialStore credentialStore,
    http.Client? httpClient,
    Future<Directory> Function()? decryptedCacheRootResolver,
  })  : _manifest = manifest,
        _credentialStore = credentialStore,
        _httpClient = httpClient ?? http.Client(),
        _decryptedCacheRootResolver = decryptedCacheRootResolver;

  final SourceManifest _manifest;
  final SourceCredentialStore _credentialStore;
  final http.Client _httpClient;
  final Future<Directory> Function()? _decryptedCacheRootResolver;

  final Map<String, Audiobook> _bookCache = {};
  final Map<String, List<AudioChapter>> _chapterCache = {};
  final Map<String, Future<File>> _inflightDecryptions = {};

  @override
  SourceManifest get manifest => _manifest;

  SourceRulesConfig get _rules => _manifest.rules ?? const SourceRulesConfig();

  @override
  bool get hasLatest =>
      _rules.latest?.path.isNotEmpty == true &&
      (_rules.showLatest || _rules.rankings.isEmpty);
  @override
  bool get hasSearch => _rules.search?.path.isNotEmpty == true;
  @override
  List<DiscoveryFeed> get categories =>
      _rules.categories.where((f) => f.query.isEmpty || hasSearch).toList();
  @override
  List<DiscoveryFeed> get rankings => _rules.rankings;

  @override
  List<DiscoveryFeed> get accountFeeds {
    if (Uri.tryParse(_manifest.baseUrl)?.scheme != 'https') return const [];
    final result = <DiscoveryFeed>[];
    void add(String id, String title, SourceRuleAction? action) {
      if (action == null ||
          !action.isFeedAction ||
          !action.requiresAuth ||
          action.itemsPath.trim().isEmpty ||
          (action.fields['id'] ?? '').trim().isEmpty ||
          (action.fields['title'] ?? '').trim().isEmpty) {
        return;
      }
      result.add(DiscoveryFeed(id: id, title: title, action: action));
    }

    add('collection', '我的收藏', _rules.collection);
    add('recent', '最近收听', _rules.recent);
    return result;
  }

  @override
  Future<List<Audiobook>> browseFeed(DiscoveryFeed feed,
      {String? period, int page = 1}) async {
    if (feed.query.isNotEmpty) return search(feed.query, page: page);
    final action = feed.action;
    if (action == null) throw StateError('音源未配置此栏目');
    final range = period ?? feed.initialPeriod;
    if (feed.periods.isNotEmpty && !feed.periods.containsKey(range)) {
      throw ArgumentError.value(range, 'period');
    }
    final json = await _executeAction(action, params: {
      'id': Uri.encodeQueryComponent(feed.id),
      'period': Uri.encodeQueryComponent(range),
      'page': '$page',
    });
    return _parseBookList(json, action);
  }

  @override
  Future<List<Audiobook>> browseLatest({int page = 1}) async {
    final action = _rules.latest;
    if (action == null || action.path.isEmpty) return const [];
    final json = await _executeAction(action, params: {'page': '$page'});
    return _parseBookList(json, action);
  }

  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return browseLatest(page: page);
    }
    final action = _rules.search;
    if (action == null || action.path.isEmpty) return const [];
    final json = await _executeAction(
      action,
      params: {
        'query': Uri.encodeQueryComponent(trimmed),
        'page': '$page',
      },
    );
    return _parseBookList(json, action);
  }

  @override
  Future<Audiobook> getDetail(String bookId) async {
    final action = _rules.detail;
    if (action == null || action.path.isEmpty) {
      final cached = _bookCache[bookId];
      if (cached != null) return cached;
      throw StateError('音源未声明 detail 解析规则');
    }

    final json = await _executeAction(
      action,
      params: {'bookId': Uri.encodeQueryComponent(bookId)},
    );
    final rawObj = action.dataPath.isNotEmpty
        ? extractByPath(json, action.dataPath)
        : json;
    if (rawObj is! Map<String, dynamic>) {
      throw StateError('书籍详情响应格式异常');
    }
    final parsed = _mapBook(rawObj, action.fields, fallbackId: bookId);
    _bookCache[parsed.id] = parsed;
    return parsed;
  }

  @override
  Future<List<AudioChapter>> getChapters(String bookId) async {
    final action = _rules.chapters;
    if (action == null || action.path.isEmpty) {
      return _chapterCache[bookId] ?? const [];
    }

    final maxCap = action.maxPageSize > 0 ? action.maxPageSize : 100;
    final pageSize = action.pageSize.clamp(1, maxCap);
    final allChapters = <AudioChapter>[];
    var totalExpected = 0;

    for (var page = 1; page <= 60; page++) {
      final json = await _executeAction(
        action,
        params: {
          'bookId': Uri.encodeQueryComponent(bookId),
          'page': '$page',
          'pageSize': '$pageSize',
        },
      );

      if (action.totalPath.isNotEmpty && totalExpected == 0) {
        final rawTotal = extractByPath(json, action.totalPath);
        totalExpected = int.tryParse(rawTotal?.toString() ?? '') ?? 0;
      }

      final rawItems = action.itemsPath.isNotEmpty
          ? extractByPath(json, action.itemsPath)
          : json;
      if (rawItems is! List || rawItems.isEmpty) {
        break;
      }

      for (var i = 0; i < rawItems.length; i++) {
        final item = rawItems[i];
        if (item is! Map<String, dynamic>) continue;
        allChapters.add(
          _mapChapter(
            item,
            action.fields,
            bookId: bookId,
            fallbackIndex: allChapters.length,
          ),
        );
      }

      if (totalExpected > 0 && allChapters.length >= totalExpected) {
        break;
      }
      if ((!action.path.contains('{page}') &&
              !action.path.contains('{offset}')) ||
          rawItems.length < pageSize) {
        break;
      }
    }

    _chapterCache[bookId] = allChapters;
    return allChapters;
  }

  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter,
      {String? qualityId,
      Directory? downloadDirectory,
      String? downloadStem,
      void Function(int, int)? onProgress,
      Future<void>? abortTrigger}) async {
    final action = _rules.stream;
    if (action == null || action.path.isEmpty) {
      _validateMediaUrl(chapter.streamUrl);
      return AudioStreamSource(
          url: chapter.streamUrl, headers: chapter.headers);
    }

    final creds = await _credentialStore.readCredentials(_manifest.id);
    final preference = (qualityId ?? creds['_quality'] ?? '').trim();
    final qualityOption = _manifest.playback?.qualityFor(preference);
    if (qualityId != null &&
        qualityId.isNotEmpty &&
        qualityOption?.id != qualityId) {
      throw StateError('该音质已不可用');
    }
    final qualityParam =
        qualityOption?.paramValue ?? (preference.isEmpty ? '1' : preference);

    final json = await _executeAction(
      action,
      params: {
        'bookId': Uri.encodeQueryComponent(chapter.bookId),
        'chapterId': Uri.encodeQueryComponent(chapter.id),
        'section': '${chapter.index + 1}',
        'quality': Uri.encodeQueryComponent(qualityParam),
      },
      creds: creds,
    );

    final dataNode = action.dataPath.isNotEmpty
        ? extractByPath(json, action.dataPath)
        : json;
    if (dataNode is! Map<String, dynamic>) {
      throw StateError('音频流解析响应格式异常');
    }

    final decryption = _manifest.playback?.decryption;
    final ekeyExpression =
        action.fields['ekey'] ?? decryption?.ekeyField ?? 'ekey';
    final ekey = extractWithFallback(dataNode, ekeyExpression);

    for (final rejectPath in action.rejectIfNonEmpty) {
      if (decryption?.enabled == true &&
          (rejectPath == ekeyExpression || rejectPath == 'ekey')) {
        // Decryption-capable clients deliberately consume the ekey field.
        continue;
      }
      final val = extractByPath(dataNode, rejectPath);
      if (val != null && val.toString().trim().isNotEmpty) {
        throw StateError('该音质为受保护加密格式，当前不支持播放或下载');
      }
    }

    final urlExpr = action.fields['url'] ?? 'url';
    final streamUrl = extractWithFallback(dataNode, urlExpr);
    if (streamUrl.isEmpty) {
      throw StateError('未获取到可用音频播放地址（可能需开通对应资源权益）');
    }

    _validateMediaUrl(streamUrl);
    final urlExtension = _extensionOfUrl(streamUrl);
    final urlLooksEncrypted = decryption?.encryptedExtensions
            .map((e) => e.toLowerCase().replaceFirst('.', ''))
            .contains(urlExtension) ??
        false;
    final qualityNeedsDecryption = qualityOption?.requiresDecryption == true;
    final urlHasPlainAudioExtension =
        _plainAudioExtensions.contains(urlExtension);
    final encrypted = ekey.isNotEmpty &&
        (urlLooksEncrypted ||
            (!urlHasPlainAudioExtension && qualityNeedsDecryption));

    if (encrypted && (decryption == null || !decryption.enabled)) {
      throw StateError('该音质为受保护加密格式，当前音源未启用解密');
    }
    if (urlLooksEncrypted && ekey.isEmpty) {
      throw StateError('该音质为 QMC2 加密流，但接口未返回解密密钥');
    }

    final playback = _manifest.playback;
    final streamHeaders = <String, String>{
      if (playback != null) ...playback.streamHeaders,
    };
    if (playback?.streamRequiresCookie == true) {
      if (Uri.parse(streamUrl).origin != Uri.parse(_manifest.baseUrl).origin) {
        throw const FormatException('禁止向其他站点发送登录信息');
      }
      final cookie = _extractAuthHeaderValue(creds);
      if (cookie.isNotEmpty) {
        streamHeaders[_manifest.auth.cookieHeader] = cookie;
      }
    }

    if (encrypted) {
      // An offline transfer owns its staging file and cancellation. Never
      // cancel or prune the temporary file used by the active player.
      if (downloadDirectory != null && downloadStem != null) {
        final media =
            await Qmc2MediaDownloader(client: _httpClient).downloadAndDecrypt(
          uri: Uri.parse(streamUrl),
          headers: streamHeaders,
          ekey: ekey,
          outputDir: downloadDirectory,
          fileStem: downloadStem,
          onProgress: onProgress,
          abortTrigger: abortTrigger,
        );
        return AudioStreamSource(url: media.file.path, isLocalFile: true);
      }
      final decryptedFile = await _resolveDecryptedFile(
        chapter: chapter,
        quality: qualityParam,
        streamUrl: streamUrl,
        streamHeaders: streamHeaders,
        ekey: ekey,
      );
      return AudioStreamSource(url: decryptedFile.path, isLocalFile: true);
    }

    return AudioStreamSource(
      url: streamUrl,
      headers: streamHeaders,
    );
  }

  /// Checks current saved credentials against `auth.checkEndpoint` and extracts `userInfoFields`.
  Future<Map<String, String>> checkAuth(
      {Map<String, String>? candidate}) async {
    final endpoint = _manifest.auth.checkEndpoint.trim();
    if (endpoint.isEmpty) return const {};

    final creds =
        candidate ?? await _credentialStore.readCredentials(_manifest.id);
    final json = await _requestAndValidate(
      method: 'GET',
      path: endpoint,
      requiresAuth: true,
      creds: creds,
      strict: true,
    );

    final info = <String, String>{};
    for (final entry in _manifest.auth.userInfoFields.entries) {
      for (final path in entry.value.split('|')) {
        final value = extractByPath(json, path.trim());
        if (value is! String && value is! num) continue;
        final text = value.toString().trim();
        if (text.isNotEmpty && text != 'null') {
          info[entry.key] = text;
          break;
        }
      }
    }
    if (_manifest.auth.userInfoFields.containsKey('userId') &&
        (info['userId'] == null || (int.tryParse(info['userId']!) ?? 1) <= 0)) {
      throw const SourceAuthExpiredException('请先完成音源登录');
    }
    return info;
  }

  /// Never send prior credentials or persist an unverified response.
  Future<({String cookie, Map<String, String> profile})> signIn({
    required String account,
    required String password,
    required String ticket,
    required String random,
  }) async {
    final config = _manifest.nativeLogin;
    if (config == null) throw StateError('此音源未配置原生登录');
    if (account.trim().isEmpty || password.isEmpty) {
      throw const SourceAuthExpiredException('请填写账号密码并完成安全验证');
    }
    if (config.captchaAppId.isNotEmpty &&
        (ticket.trim().isEmpty || random.trim().isEmpty)) {
      throw const SourceAuthExpiredException('请填写账号密码并完成安全验证');
    }
    final fields = config.fields;
    final cookies = <String, String>{};
    final encodedPassword = switch (config.passwordEncoding) {
      'md5' => md5.convert(utf8.encode(password)).toString(),
      'base64' => base64Encode(utf8.encode(password)),
      _ => password,
    };
    final values = <String, String>{
      fields['account']!: account.trim(),
      fields['password']!: encodedPassword,
      fields['ticket']!: ticket,
      fields['random']!: random,
    };
    for (final entry in config.extraFields.entries) {
      var value = entry.value;
      value = value.replaceAll('{account}', account.trim());
      value = value.replaceAll('{password}', encodedPassword);
      value = value.replaceAll('{ticket}', ticket);
      value = value.replaceAll('{random}', random);
      values[entry.key] = value;
    }
    final asForm = config.format == 'form' || config.format == 'md5_form';
    final response = await _requestAndValidate(
      method: config.method,
      path: config.path,
      requiresAuth: false,
      creds: const {},
      strict: true,
      baseUrlOverride: config.baseUrl,
      formBody: asForm ? values : null,
      body: asForm ? null : values,
      receiveCookies: cookies,
    );
    return _verifyLogin(response, cookies,
        loginBase: config.baseUrl,
        sessionPath: config.sessionPath,
        cookieName: config.sessionCookieName);
  }

  Future<({String cookie, Map<String, String> profile})> _verifyLogin(
    Map<String, dynamic> response,
    Map<String, String> cookies, {
    required String loginBase,
    required String sessionPath,
    required String cookieName,
  }) async {
    final api = Uri.parse(_manifest.baseUrl);
    // Cookies scoped to the login host are not valid on a different API host.
    if (loginBase.isNotEmpty && Uri.parse(loginBase).origin != api.origin) {
      cookies.clear();
    }
    if (!cookies.containsKey(cookieName) && sessionPath.isNotEmpty) {
      final value = extractWithFallback(response, sessionPath);
      if (value.isNotEmpty &&
          value != 'null' &&
          RegExp(r'^[A-Za-z][A-Za-z0-9_-]*$').hasMatch(cookieName) &&
          !RegExp(r'[\s;,\x00-\x1f\x7f]').hasMatch(value)) {
        cookies[cookieName] = value;
      }
    }
    if (cookies.isEmpty) {
      throw const SourceLoginFailure('登录接口没有返回可用的会话，请更新音源或使用网页登录');
    }
    final cookie = cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
    try {
      final profile = await checkAuth(candidate: {'cookie': cookie});
      return (cookie: cookie, profile: profile);
    } on SourceAuthExpiredException {
      throw const SourceLoginFailure('已收到登录结果，但音源未确认账号，请使用网页登录');
    } on FormatException {
      throw const SourceLoginFailure('账号信息格式不匹配，请更新音源');
    } on Exception {
      throw const SourceLoginFailure('暂时无法核对账号信息，请检查网络后重试');
    }
  }

  /// Requests a one-time SMS code using only the declarative source fields.
  Future<void> requestPhoneCode({
    required String phone,
    required String ticket,
    required String random,
  }) async {
    final config = _manifest.nativeLogin?.phoneCode;
    if (config == null) throw StateError('此音源未配置短信登录');
    final number = config.requestNumber(phone);
    if (number.isEmpty) {
      throw const SourceAuthExpiredException('请输入手机号');
    }
    if (config.captchaAppId.isNotEmpty &&
        (ticket.trim().isEmpty || random.trim().isEmpty)) {
      throw const SourceAuthExpiredException('请先完成安全验证');
    }
    final values = <String, String>{
      config.requestFields['phone']!: number,
      config.requestFields['ticket']!: ticket,
      config.requestFields['random']!: random,
      if (config.requestFields['loginKey'] case final key?) key: '',
    };
    for (final entry in config.requestExtraFields.entries) {
      values[entry.key] = _replaceLoginPlaceholders(entry.value,
          phone: number, ticket: ticket, random: random);
    }
    final path = config.requestMethod == 'GET'
        ? _appendQuery(config.requestPath, values)
        : config.requestPath;
    await _requestAndValidate(
      method: config.requestMethod,
      requestingCode: true,
      path: path,
      requiresAuth: false,
      creds: const {},
      strict: true,
      baseUrlOverride:
          config.requestBaseUrl.isEmpty ? null : config.requestBaseUrl,
      formBody: config.requestMethod == 'POST' && config.format == 'form'
          ? values
          : null,
      body: config.requestMethod == 'POST' && config.format == 'json'
          ? values
          : null,
    );
  }

  /// Exchanges a phone number and SMS code for the same verified session used
  /// by password login, then validates the returned account before persistence.
  Future<({String cookie, Map<String, String> profile})> signInWithPhoneCode({
    required String phone,
    required String code,
  }) async {
    final native = _manifest.nativeLogin;
    final config = native?.phoneCode;
    if (config == null) throw StateError('此音源未配置短信登录');
    final loginBase = config.baseUrl.isEmpty ? native!.baseUrl : config.baseUrl;
    final number = config.localNumber(phone);
    if (number.isEmpty || code.trim().isEmpty) {
      throw const SourceAuthExpiredException('请输入手机号和验证码');
    }
    final values = <String, String>{
      config.fields['phone']!: number,
      config.fields['code']!: code.trim(),
      config.fields['loginKey']!: '',
    };
    for (final entry in config.extraFields.entries) {
      values[entry.key] = _replaceLoginPlaceholders(entry.value,
          phone: number, code: code.trim());
    }
    final cookies = <String, String>{};
    final response = await _requestAndValidate(
      method: config.method,
      path: config.path,
      requiresAuth: false,
      creds: const {},
      strict: true,
      baseUrlOverride: loginBase,
      formBody: config.format == 'form' ? values : null,
      body: config.format == 'json' ? values : null,
      receiveCookies: cookies,
    );
    return _verifyLogin(response, cookies,
        loginBase: loginBase,
        sessionPath: config.sessionPath,
        cookieName: config.sessionCookieName);
  }

  String _replaceLoginPlaceholders(String input,
      {String phone = '',
      String code = '',
      String ticket = '',
      String random = ''}) {
    return input
        .replaceAll('{phone}', phone)
        .replaceAll('{code}', code)
        .replaceAll('{ticket}', ticket)
        .replaceAll('{random}', random);
  }

  String _appendQuery(String path, Map<String, String> values) {
    final uri = Uri.parse(path);
    final query = <String, String>{...uri.queryParameters, ...values};
    return uri.replace(queryParameters: query).toString();
  }

  /// Calls `auth.logoutEndpoint` if configured and clears locally stored credentials.
  Future<void> logout() async {
    final endpoint = _manifest.auth.logoutEndpoint.trim();
    if (endpoint.isNotEmpty) {
      try {
        final creds = await _credentialStore.readCredentials(_manifest.id);
        await _requestAndValidate(
          method: 'GET',
          path: endpoint,
          requiresAuth: false,
          creds: creds,
        );
      } catch (_) {
        // Ignore network errors while clearing local credentials.
      }
    }
    await _credentialStore.clearCredentials(_manifest.id);
  }

  Future<PlaybackProgress?> readProgress(
      String bookId, List<AudioChapter> chapters) async {
    if (!_manifest.supportsProgressSync || chapters.isEmpty) return null;
    final recent = _rules.recent!;
    final config = _rules.progressSync!;
    final reply = await _requestAndValidate(
      method: 'GET',
      path: recent.path,
      requiresAuth: true,
      strict: true,
      creds: await _credentialStore.readCredentials(_manifest.id),
    );
    final items = extractByPath(reply, recent.itemsPath);
    if (items is! List) throw const FormatException('收听记录格式异常');
    PlaybackProgress? latest;
    for (final item in items.whereType<Map<String, dynamic>>()) {
      String read(String key) =>
          extractWithFallback(item, recent.fields[key] ?? '');
      if (read('id') != bookId ||
          config.match.entries
              .any((e) => item[e.key]?.toString() != e.value.toString())) {
        continue;
      }
      final id = read('chapterId');
      final section = int.tryParse(read('lastSection'));
      final hasId = id.isNotEmpty && id != '0' && id != '-1';
      final chapter = chapters
          .where((c) =>
              c.bookId == bookId &&
              (hasId ? c.id == id : c.index + 1 == section))
          .firstOrNull;
      final seconds = double.tryParse(read('lastPositionSec'));
      if (chapter == null ||
          seconds == null ||
          !seconds.isFinite ||
          (seconds < 0 && seconds != -1) ||
          seconds > 86400 * 30) {
        continue;
      }
      final ms = seconds < 0 ? 0 : (seconds * 1000).round();
      final date = _recordDate(read('updatedAt'));
      if (latest != null &&
          (date == null ||
              latest.updatedAt != null && !date.isAfter(latest.updatedAt!))) {
        continue;
      }
      latest = PlaybackProgress(
        bookId: bookId,
        chapterId: chapter.id,
        updatedAt: date,
        positionMs:
            chapter.durationMs > 0 ? ms.clamp(0, chapter.durationMs) : ms,
      );
    }
    return latest;
  }

  static DateTime? _recordDate(String value) {
    final numeric = int.tryParse(value);
    final timestamp = numeric == null
        ? DateTime.tryParse(value.replaceAll('/', '-'))
        : numeric > 0 && numeric < 10000000000000
            ? DateTime.fromMillisecondsSinceEpoch(
                numeric < 100000000000 ? numeric * 1000 : numeric)
            : null;
    if (timestamp == null ||
        timestamp.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      return null;
    }
    return timestamp;
  }

  Future<void> writeProgress(ListeningRecord record) async {
    if (!_manifest.supportsProgressSync ||
        record.book.sourceId != manifest.id ||
        record.chapter.bookId != record.book.id ||
        record.position.isNegative ||
        record.listenedSeconds < 0) {
      throw StateError('音源与收听记录不匹配');
    }
    final config = _rules.progressSync!;
    final keys = config.fields;
    final size = _rules.chapters?.pageSize ?? 1;
    Object id(String value) => int.tryParse(value) ?? value;
    final data = <String, Object>{
      ...config.match,
      keys['bookId']!: id(record.book.id),
      keys['chapterId']!: id(record.chapter.id),
      keys['title']!: record.book.title,
      keys['section']!: record.chapter.index + 1,
      keys['page']!: record.chapter.index ~/ (size > 0 ? size : 1) + 1,
      keys['positionSec']!: record.position.inSeconds,
      keys['listenedSec']!: record.listenedSeconds,
      keys['updatedAt']!:
          record.updatedAt.toLocal().toString().split('.').first,
    };
    // JSON list serialized inside a single string field, as specified by this protocol.
    await _requestAndValidate(
      method: 'POST',
      path: config.path,
      requiresAuth: true,
      strict: true,
      creds: await _credentialStore.readCredentials(_manifest.id),
      body: {
        config.listField: jsonEncode({
          config.listField: [data]
        })
      },
    );
  }

  Future<Map<String, dynamic>> _executeAction(
    SourceRuleAction action, {
    required Map<String, String> params,
    Map<String, String>? creds,
  }) async {
    final size = action.pageSize
        .clamp(1, action.maxPageSize > 0 ? action.maxPageSize : 50);
    final page = int.tryParse(params['page'] ?? '') ?? 1;
    var path = action.path
        .replaceAll('{pageSize}', '$size')
        .replaceAll('{offset}', '${(page - 1) * size}');
    params.forEach((key, value) {
      path = path.replaceAll('{$key}', value);
    });

    Map<String, Object>? body;
    if (action.method == 'POST') {
      final values = <String, Object>{};
      for (final entry in action.body.entries) {
        var value = entry.value
            .replaceAll('{pageSize}', '$size')
            .replaceAll('{offset}', '${(page - 1) * size}');
        params.forEach((key, replacement) {
          value = value.replaceAll('{$key}', replacement);
        });
        values[entry.key] = value;
      }
      body = values;
    }

    final loadedCreds = action.requiresAuth
        ? creds ?? await _credentialStore.readCredentials(_manifest.id)
        : const <String, String>{};
    return _requestAndValidate(
      method: action.method,
      path: path,
      requiresAuth: action.requiresAuth,
      creds: loadedCreds,
      body: body,
    );
  }

  Future<Map<String, dynamic>> _requestAndValidate({
    required String method,
    required String path,
    required bool requiresAuth,
    required Map<String, String> creds,
    Map<String, Object>? body,
    Map<String, String>? formBody,
    Map<String, String>? receiveCookies,
    String? baseUrlOverride,
    bool strict = false,
    bool requestingCode = false,
  }) async {
    final authValue = _extractAuthHeaderValue(creds);
    if (requiresAuth && authValue.isEmpty) {
      throw const SourceAuthExpiredException('当前操作需要先登录或配置音源凭据');
    }

    if (body != null && formBody != null) {
      throw const FormatException('账号请求不能同时使用 JSON 和表单体');
    }
    final uri = _resolveUri(path, baseUrlOverride: baseUrlOverride);
    final base = Uri.parse((baseUrlOverride?.trim().isNotEmpty == true
            ? baseUrlOverride!.trim()
            : _manifest.baseUrl)
        .replaceAll(RegExp(r'/+$'), ''));
    if (!['http', 'https'].contains(uri.scheme) ||
        uri.origin != base.origin ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('音源接口必须与服务地址同源');
    }
    final headers = <String, String>{
      'Accept': 'application/json, text/plain, */*',
      ..._manifest.headers,
    };
    if (authValue.isNotEmpty) {
      headers[_manifest.auth.cookieHeader] = authValue;
    }

    final request = http.Request(method, uri)
      ..followRedirects = !strict && !requiresAuth && authValue.isEmpty
      ..headers.addAll(headers);
    if (body != null) {
      if (uri.scheme != 'https' || method != 'POST') {
        throw const FormatException('账号请求仅支持 HTTPS POST');
      }
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.headers['Origin'] = base.origin;
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    if (formBody != null) {
      if (uri.scheme != 'https' || method != 'POST') {
        throw const FormatException('账号请求仅支持 HTTPS POST');
      }
      request.headers['Content-Type'] =
          'application/x-www-form-urlencoded; charset=utf-8';
      request.headers['Origin'] = base.origin;
      request.body = Uri(queryParameters: formBody).query;
    }
    final response = await _httpClient
        .send(request)
        .then(http.Response.fromStream)
        .timeout(Duration(seconds: strict ? 10 : 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (const {408, 502, 503, 504}.contains(response.statusCode)) {
        throw TemporarySourceException(response.statusCode);
      }
      if (strict && !requiresAuth) {
        throw SourceLoginFailure('登录服务请求失败（HTTP ${response.statusCode}）');
      }
      throw Exception('音源请求失败 (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('音源返回内容不是 JSON 对象');
    }

    final statusField = _rules.statusField;
    if (statusField.isNotEmpty) {
      final statusRaw = extractByPath(decoded, statusField);
      if (strict && _rules.successValues.isNotEmpty && statusRaw == null) {
        throw const FormatException('音源未返回操作结果');
      }
      if (statusRaw != null) {
        final statusStr = statusRaw.toString();
        final msg = _rules.messageField.isNotEmpty
            ? extractWithFallback(decoded, _rules.messageField)
            : '';

        if (strict &&
            !requiresAuth &&
            _rules.successValues.isNotEmpty &&
            !_rules.successValues.contains(statusStr)) {
          final hint = RegExp(r'^-?\d{1,6}$').hasMatch(statusStr)
              ? '（状态码 $statusStr）'
              : '';
          if (requestingCode) {
            throw SourceLoginFailure('音源拒绝了验证码请求$hint，未确认发出短信');
          }
          throw SourceLoginFailure('音源未接受本次验证$hint，请核对登录信息或使用网页登录');
        }
        if (_manifest.auth.expiredStatuses.contains(statusStr)) {
          throw SourceAuthExpiredException(
            msg.isNotEmpty ? msg : '登录态已失效，请重新登录（状态码 $statusStr）',
          );
        }

        if (_rules.successValues.isNotEmpty &&
            !_rules.successValues.contains(statusStr)) {
          throw Exception(
            msg.isNotEmpty ? msg : '音源业务返回异常（状态码 $statusStr）',
          );
        }
      }
    }

    if (receiveCookies != null) {
      for (final header
          in response.headersSplitValues['set-cookie'] ?? const <String>[]) {
        try {
          final cookie = Cookie.fromSetCookieValue(header);
          final domain =
              cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
          if (domain != null &&
              domain != uri.host &&
              !uri.host.endsWith('.$domain')) {
            continue;
          }
          if (cookie.value.isEmpty ||
              (cookie.maxAge ?? 1) <= 0 ||
              (cookie.maxAge == null &&
                  cookie.expires?.isBefore(DateTime.now()) == true)) {
            receiveCookies.remove(cookie.name);
          } else {
            receiveCookies[cookie.name] = cookie.value;
          }
        } on FormatException {
          // Invalid optional cookies are not part of the authenticated session.
        }
      }
    }
    return decoded;
  }

  static void _validateMediaUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('音源没有返回有效的网络音频地址');
    }
  }

  Uri _resolveUri(String rawPath, {String? baseUrlOverride}) {
    final trimmed = rawPath.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return Uri.parse(trimmed);
    }
    final base = (baseUrlOverride?.trim().isNotEmpty == true
            ? baseUrlOverride!.trim()
            : _manifest.baseUrl.trim())
        .replaceAll(RegExp(r'/+$'), '');
    final suffix = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return Uri.parse('$base$suffix');
  }

  String _extractAuthHeaderValue(Map<String, String> creds) {
    final directCookie = (creds['cookie'] ?? '').trim();
    if (directCookie.isNotEmpty) return directCookie;
    for (final field in _manifest.auth.fields) {
      if (field.key == '_quality') continue;
      final val = (creds[field.key] ?? '').trim();
      if (val.isNotEmpty) return val;
    }
    return '';
  }

  static const Set<String> _plainAudioExtensions = {
    'mp3',
    'm4a',
    'm4b',
    'aac',
    'ogg',
    'oga',
    'flac',
    'opus',
    'wav',
  };

  String _extensionOfUrl(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    final extension = p.extension(path).toLowerCase();
    if (extension.isEmpty) return '';
    return extension.replaceFirst('.', '');
  }

  Future<File> _resolveDecryptedFile({
    required AudioChapter chapter,
    required String quality,
    required String streamUrl,
    required Map<String, String> streamHeaders,
    required String ekey,
  }) async {
    final directory = await _decryptedDirectoryFor(chapter);
    final stem = '${_safeSlug(chapter.id)}_q${_safeSlug(quality)}';

    final cached = await _findDecryptedFile(directory, stem);
    if (cached != null) return cached;

    final inflightKey = '${directory.path}|$stem';
    final pending = _inflightDecryptions[inflightKey];
    if (pending != null) return pending;

    final future = () async {
      final media =
          await Qmc2MediaDownloader(client: _httpClient).downloadAndDecrypt(
        uri: Uri.parse(streamUrl),
        headers: streamHeaders,
        ekey: ekey,
        outputDir: directory,
        fileStem: stem,
      );
      unawaited(_pruneDecryptedDirectory(directory));
      return media.file;
    }();

    _inflightDecryptions[inflightKey] = future;
    try {
      return await future;
    } finally {
      _inflightDecryptions.remove(inflightKey);
    }
  }

  Future<Directory> _decryptedDirectoryFor(AudioChapter chapter) async {
    final root = await (_decryptedCacheRootResolver ?? _defaultCacheRoot)();
    final directory = Directory(
      p.join(root.path, _manifest.id, _safeSlug(chapter.bookId)),
    );
    await directory.create(recursive: true);
    return directory;
  }

  static Future<Directory> _defaultCacheRoot() async {
    final temp = await getTemporaryDirectory();
    return Directory(p.join(temp.path, 'echo_shelf_decrypted'));
  }

  Future<File?> _findDecryptedFile(Directory directory, String stem) async {
    for (final extension in const [
      '.mp3',
      '.ogg',
      '.flac',
      '.m4a',
      '.aac',
      '.wav'
    ]) {
      final file = File(p.join(directory.path, '$stem$extension'));
      if (await file.exists() && await file.length() > 0) {
        return file;
      }
    }
    return null;
  }

  Future<void> _pruneDecryptedDirectory(Directory directory) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    try {
      await for (final entity in directory.list()) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (stat.modified.isBefore(cutoff)) {
          await entity.delete();
        }
      }
    } catch (_) {
      // Cache pruning is best-effort.
    }
  }

  String _safeSlug(String input) {
    final normalized = input.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    if (normalized.isEmpty) return 'item';
    return normalized.length > 48 ? normalized.substring(0, 48) : normalized;
  }

  List<Audiobook> _parseBookList(
    Map<String, dynamic> json,
    SourceRuleAction action,
  ) {
    final rawItems = action.itemsPath.isNotEmpty
        ? extractByPath(json, action.itemsPath)
        : json;
    if (rawItems is! List) return const [];

    final books = <Audiobook>[];
    for (final item in rawItems) {
      if (item is! Map<String, dynamic>) continue;
      final book = _mapBook(item, action.fields);
      if (book.id.isNotEmpty && book.title.isNotEmpty) {
        _bookCache[book.id] = book;
        books.add(book);
      }
    }
    return books;
  }

  Audiobook _mapBook(
    Map<String, dynamic> item,
    Map<String, String> fields, {
    String fallbackId = '',
  }) {
    String readStr(String key, String defaultPath) {
      return extractWithFallback(item, fields[key] ?? defaultPath);
    }

    int readInt(String key, String defaultPath) {
      final raw = readStr(key, defaultPath);
      return int.tryParse(raw) ?? (double.tryParse(raw)?.round() ?? 0);
    }

    final id = readStr('id', 'id');
    int durationSeconds(String key) {
      if (fields.containsKey('${key}Ms')) {
        return readInt('${key}Ms', key) ~/ 1000;
      }
      return readInt('${key}Sec', key);
    }

    final authors = extractByPath(item, fields['authors'] ?? '');
    final names = <String>[];
    if (authors is List) {
      for (final person in authors) {
        final name = [
          for (final part in ['authorFirst', 'authorLast'])
            extractWithFallback(person, fields[part] ?? '')
        ].where((part) => part.isNotEmpty).join(' ');
        if (name.isNotEmpty) names.add(name);
      }
    }
    final chapters = extractByPath(item, fields['chapterItems'] ?? '');
    final tagsExpr = fields['tags'] ?? 'tags';
    final tags = extractStringList(item, tagsExpr);

    return Audiobook(
      id: id.isEmpty ? fallbackId : id,
      sourceId: _manifest.id,
      title: readStr('title', 'title'),
      author: names.isEmpty ? readStr('author', 'author') : names.join(' / '),
      narrator: readStr('narrator', 'narrator'),
      coverUrl: readStr('coverUrl', 'coverUrl'),
      description: _stripHtml(readStr('description', 'description')),
      tags: tags,
      totalChapters: chapters is List
          ? chapters.length
          : readInt('totalChapters', 'totalChapters'),
      defaultSkipIntroSec: durationSeconds('openingDuration'),
      defaultSkipOutroSec: durationSeconds('endingDuration'),
    );
  }

  AudioChapter _mapChapter(
    Map<String, dynamic> item,
    Map<String, String> fields, {
    required String bookId,
    required int fallbackIndex,
  }) {
    String readStr(String key, String defaultPath) {
      return extractWithFallback(item, fields[key] ?? defaultPath);
    }

    final id = readStr('id', 'id');
    final title = readStr('title', 'title');
    final sectionNum = int.tryParse(readStr('section', 'section'));
    final durationSec =
        double.tryParse(readStr('durationSec', 'durationSec')) ??
            (double.tryParse(readStr('duration', 'duration')) ?? 0);
    final payFlag =
        num.tryParse(readStr('requiresAuthWhenPositive', 'payType')) ?? 0;

    return AudioChapter(
      id: id.isEmpty ? '${bookId}_$fallbackIndex' : id,
      bookId: bookId,
      title: title.isEmpty ? '第 ${fallbackIndex + 1} 章' : title,
      index: (sectionNum != null && sectionNum > 0)
          ? sectionNum - 1
          : fallbackIndex,
      streamUrl: readStr('streamUrl', 'streamUrl'),
      durationMs: (durationSec * 1000).round(),
      requiresAuth: payFlag > 0,
    );
  }

  static String _stripHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Extracts a nested value by dot-separated path (e.g. `data.detail.name`).
  static dynamic extractByPath(dynamic root, String path) {
    if (root == null || path.trim().isEmpty) return null;
    dynamic current = root;
    for (final segment in path.trim().split('.')) {
      if (current is Map) {
        current = current[segment];
      } else if (current is List) {
        final idx = int.tryParse(segment);
        if (idx == null || idx < 0 || idx >= current.length) return null;
        current = current[idx];
      } else {
        return null;
      }
      if (current == null) return null;
    }
    return current;
  }

  /// Extracts a trimmed string using `|` fallback paths (e.g. `bestCover|cover`).
  static String extractWithFallback(dynamic root, String expr) {
    for (final candidate in expr.split('|')) {
      final value = extractByPath(root, candidate.trim());
      if (value != null) {
        final str = value.toString().trim();
        if (str.isNotEmpty) return str;
      }
    }
    return '';
  }

  /// Extracts a deduplicated list of strings using `,` combined paths.
  static List<String> extractStringList(dynamic root, String expr) {
    final result = <String>[];
    for (final part in expr.split(',')) {
      final raw = extractByPath(root, part.trim());
      if (raw is List) {
        for (final el in raw) {
          final s = el.toString().trim();
          if (s.isNotEmpty && !result.contains(s)) result.add(s);
        }
      } else if (raw != null) {
        final s = raw.toString().trim();
        if (s.isNotEmpty && !result.contains(s)) result.add(s);
      }
    }
    return result;
  }
}
