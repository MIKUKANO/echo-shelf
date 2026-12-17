/// Field declaration for per-source user configuration or credentials.
class SourceAuthField {
  const SourceAuthField({
    required this.key,
    required this.label,
    this.secret = false,
    this.required = false,
    this.placeholder = '',
  });

  final String key;
  final String label;
  final bool secret;
  final bool required;
  final String placeholder;

  factory SourceAuthField.fromJson(Map<String, dynamic> json) {
    return SourceAuthField(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      secret: json['secret'] == true,
      required: json['required'] == true,
      placeholder: (json['placeholder'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'key': key,
      'label': label,
      'secret': secret,
      'required': required,
      'placeholder': placeholder,
    };
  }
}

/// Optional WebView login behavior configuration declared by a source.
class SourceWebViewConfig {
  const SourceWebViewConfig({
    this.allowExternalSchemes = const [],
    this.cookieDomains = const [],
    this.successUrlPatterns = const [],
    this.interceptRedirectHosts = const [],
  });

  final List<String> allowExternalSchemes;
  final List<String> cookieDomains;
  final List<String> successUrlPatterns;
  final List<String> interceptRedirectHosts;

  factory SourceWebViewConfig.fromJson(Map<String, dynamic> json) {
    List<String> strList(String key) {
      final raw = json[key];
      return raw is List ? raw.map((e) => e.toString()).toList() : const [];
    }

    return SourceWebViewConfig(
      allowExternalSchemes: strList('allowExternalSchemes'),
      cookieDomains: strList('cookieDomains'),
      successUrlPatterns: strList('successUrlPatterns'),
      interceptRedirectHosts: strList('interceptRedirectHosts'),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'allowExternalSchemes': allowExternalSchemes,
      'cookieDomains': cookieDomains,
      'successUrlPatterns': successUrlPatterns,
      'interceptRedirectHosts': interceptRedirectHosts,
    };
  }
}

/// Source-level authentication mode and verification declaration.
class SourceAuthConfig {
  const SourceAuthConfig({
    this.mode = 'none',
    this.loginUrl = '',
    this.loginUserAgent = '',
    this.checkEndpoint = '',
    this.logoutEndpoint = '',
    this.cookieHeader = 'Cookie',
    this.expiredStatuses = const [],
    this.methods = const [],
    this.userInfoFields = const {},
    this.webView,
    this.fields = const [],
  });

  final String mode;
  final String loginUrl;
  final String loginUserAgent;
  final String checkEndpoint;
  final String logoutEndpoint;
  final String cookieHeader;
  final List<String> expiredStatuses;
  final List<String> methods;
  final Map<String, String> userInfoFields;
  final SourceWebViewConfig? webView;
  final List<SourceAuthField> fields;

  bool get requiresCredentials => mode != 'none';

  factory SourceAuthConfig.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final rawExpired = json['expiredStatuses'];
    final rawMethods = json['methods'];
    final rawUserFields = json['userInfoFields'];
    final rawWebView = json['webView'];

    return SourceAuthConfig(
      mode: (json['mode'] ?? 'none').toString(),
      loginUrl: (json['loginUrl'] ?? '').toString(),
      loginUserAgent: (json['loginUserAgent'] ?? '').toString(),
      checkEndpoint: (json['checkEndpoint'] ?? '').toString(),
      logoutEndpoint: (json['logoutEndpoint'] ?? '').toString(),
      cookieHeader: (json['cookieHeader'] ?? 'Cookie').toString().isEmpty
          ? 'Cookie'
          : (json['cookieHeader'] ?? 'Cookie').toString(),
      expiredStatuses: rawExpired is List
          ? rawExpired.map((e) => e.toString()).toList()
          : const [],
      methods: rawMethods is List
          ? rawMethods.map((e) => e.toString()).toList()
          : const [],
      userInfoFields: rawUserFields is Map
          ? rawUserFields.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      webView: rawWebView is Map<String, dynamic>
          ? SourceWebViewConfig.fromJson(rawWebView)
          : null,
      fields: rawFields is List
          ? rawFields
              .whereType<Map<String, dynamic>>()
              .map(SourceAuthField.fromJson)
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mode': mode,
      'loginUrl': loginUrl,
      'loginUserAgent': loginUserAgent,
      'checkEndpoint': checkEndpoint,
      'logoutEndpoint': logoutEndpoint,
      'cookieHeader': cookieHeader,
      'expiredStatuses': expiredStatuses,
      'methods': methods,
      'userInfoFields': userInfoFields,
      if (webView != null) 'webView': webView!.toJson(),
      'fields': fields.map((f) => f.toJson()).toList(),
    };
  }
}

/// Playable quality/format option declared by a source.
class SourceQualityOption {
  const SourceQualityOption({
    required this.id,
    required this.label,
    required this.paramValue,
    required this.format,
    this.bitrateKbps = 0,
    this.requiresVip = false,
    this.requiresDecryption = false,
    this.isDefault = false,
  });

  final String id;
  final String label;
  final String paramValue;
  final String format;
  final int bitrateKbps;
  final bool requiresVip;
  final bool requiresDecryption;
  final bool isDefault;

  factory SourceQualityOption.fromJson(Map<String, dynamic> json) {
    return SourceQualityOption(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      paramValue: (json['paramValue'] ?? '').toString(),
      format: (json['format'] ?? '').toString(),
      bitrateKbps: (json['bitrateKbps'] as num?)?.toInt() ?? 0,
      requiresVip: json['requiresVip'] == true,
      requiresDecryption: json['requiresDecryption'] == true,
      isDefault: json['default'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'label': label,
      'paramValue': paramValue,
      'format': format,
      if (bitrateKbps > 0) 'bitrateKbps': bitrateKbps,
      'requiresVip': requiresVip,
      'requiresDecryption': requiresDecryption,
      'default': isDefault,
    };
  }
}

/// Optional QMC2 decryption declaration for encrypted stream qualities.
class SourceDecryptionConfig {
  const SourceDecryptionConfig({
    this.enabled = false,
    this.ekeyField = 'ekey',
    this.encryptedExtensions = const ['mgg', 'mflac', 'mmp4'],
    this.outputFormat = 'auto',
  });

  final bool enabled;
  final String ekeyField;
  final List<String> encryptedExtensions;
  final String outputFormat;

  factory SourceDecryptionConfig.fromJson(Map<String, dynamic> json) {
    final rawExtensions = json['encryptedExtensions'];
    return SourceDecryptionConfig(
      enabled: json['enabled'] == true,
      ekeyField: (json['ekeyField'] ?? 'ekey').toString(),
      encryptedExtensions: rawExtensions is List
          ? rawExtensions.map((e) => e.toString()).toList()
          : const ['mgg', 'mflac', 'mmp4'],
      outputFormat: (json['outputFormat'] ?? 'auto').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      'ekeyField': ekeyField,
      'encryptedExtensions': encryptedExtensions,
      'outputFormat': outputFormat,
    };
  }
}

/// Playback, download, and multi-quality metadata for a source.
class SourcePlaybackConfig {
  const SourcePlaybackConfig({
    this.supportsDownload = true,
    this.exportable = false,
    this.mediaFormat = '',
    this.filenameTemplate = '',
    this.streamTtlSeconds = 0,
    this.maxConcurrency = 1,
    this.streamRequiresCookie = false,
    this.strictAudio = false,
    this.fallbackHosts = const [],
    this.defaultQuality = '',
    this.qualities = const [],
    this.streamHeaders = const {},
    this.decryption,
  });

  final bool supportsDownload;
  final bool exportable;
  final String mediaFormat;
  final String filenameTemplate;
  final int streamTtlSeconds;
  final int maxConcurrency;
  final bool streamRequiresCookie;
  final bool strictAudio;
  final List<String> fallbackHosts;
  final String defaultQuality;
  final List<SourceQualityOption> qualities;
  final Map<String, String> streamHeaders;
  final SourceDecryptionConfig? decryption;

  SourceQualityOption? qualityFor(String? preference) {
    for (final value in [preference?.trim(), defaultQuality.trim()]) {
      if (value == null || value.isEmpty) continue;
      for (final option in qualities) {
        if (option.id == value || option.paramValue == value) return option;
      }
    }
    return qualities.where((q) => q.isDefault).firstOrNull ??
        qualities.firstOrNull;
  }

  factory SourcePlaybackConfig.fromJson(Map<String, dynamic> json) {
    final rawHosts = json['fallbackHosts'];
    final rawQualities = json['qualities'];
    final rawStreamHeaders = json['streamHeaders'];
    final rawDecryption = json['decryption'];

    return SourcePlaybackConfig(
      supportsDownload: json['supportsDownload'] != false,
      exportable: json['exportable'] == true,
      mediaFormat: (json['mediaFormat'] ?? '').toString(),
      filenameTemplate: (json['filenameTemplate'] ?? '').toString(),
      streamTtlSeconds: (json['streamTtlSeconds'] as num?)?.toInt() ?? 0,
      maxConcurrency: (json['maxConcurrency'] as num?)?.toInt() ?? 1,
      streamRequiresCookie: json['streamRequiresCookie'] == true,
      strictAudio: json['strictAudio'] == true,
      fallbackHosts: rawHosts is List
          ? rawHosts.map((e) => e.toString()).toList()
          : const [],
      defaultQuality: (json['defaultQuality'] ?? '').toString(),
      qualities: rawQualities is List
          ? rawQualities
              .whereType<Map<String, dynamic>>()
              .map(SourceQualityOption.fromJson)
              .toList()
          : const [],
      streamHeaders: rawStreamHeaders is Map
          ? rawStreamHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      decryption: rawDecryption is Map<String, dynamic>
          ? SourceDecryptionConfig.fromJson(rawDecryption)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'supportsDownload': supportsDownload,
      'exportable': exportable,
      'mediaFormat': mediaFormat,
      'filenameTemplate': filenameTemplate,
      if (streamTtlSeconds > 0) 'streamTtlSeconds': streamTtlSeconds,
      'maxConcurrency': maxConcurrency,
      'streamRequiresCookie': streamRequiresCookie,
      if (strictAudio) 'strictAudio': true,
      'fallbackHosts': fallbackHosts,
      'defaultQuality': defaultQuality,
      'qualities': qualities.map((q) => q.toJson()).toList(),
      'streamHeaders': streamHeaders,
      if (decryption != null) 'decryption': decryption!.toJson(),
    };
  }
}

/// Declarative HTTP request + JSON field extraction rule for a source action.
class SourceRuleAction {
  const SourceRuleAction({
    this.method = 'GET',
    required this.path,
    this.requiresAuth = false,
    this.pageSize = 20,
    this.maxPageSize = 50,
    this.itemsPath = '',
    this.dataPath = '',
    this.totalPath = '',
    this.fields = const {},
    this.rejectIfNonEmpty = const [],
  });

  final String method;
  final String path;
  final bool requiresAuth;
  final int pageSize;
  final int maxPageSize;
  final String itemsPath;
  final String dataPath;
  final String totalPath;
  final Map<String, String> fields;
  final List<String> rejectIfNonEmpty;

  factory SourceRuleAction.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final rawReject = json['rejectIfNonEmpty'];
    return SourceRuleAction(
      method: (json['method'] ?? 'GET').toString().toUpperCase(),
      path: (json['path'] ?? '').toString(),
      requiresAuth: json['requiresAuth'] == true,
      pageSize: (json['pageSize'] as num?)?.toInt() ?? 20,
      maxPageSize: (json['maxPageSize'] as num?)?.toInt() ?? 50,
      itemsPath: (json['itemsPath'] ?? '').toString(),
      dataPath: (json['dataPath'] ?? '').toString(),
      totalPath: (json['totalPath'] ?? '').toString(),
      fields: rawFields is Map
          ? rawFields.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      rejectIfNonEmpty: rawReject is List
          ? rawReject.map((e) => e.toString()).toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'method': method,
      'path': path,
      'requiresAuth': requiresAuth,
      'pageSize': pageSize,
      'maxPageSize': maxPageSize,
      'itemsPath': itemsPath,
      'dataPath': dataPath,
      'totalPath': totalPath,
      'fields': fields,
      'rejectIfNonEmpty': rejectIfNonEmpty,
    };
  }
}

/// A named category or chart. A category may reuse the source's search rule.
class DiscoveryFeed {
  const DiscoveryFeed({
    required this.id,
    required this.title,
    this.action,
    this.query = '',
    this.periods = const {},
    this.defaultPeriod = '',
  });

  final String id, title, query, defaultPeriod;
  final SourceRuleAction? action;
  final Map<String, String> periods;

  String get initialPeriod => periods.containsKey(defaultPeriod)
      ? defaultPeriod
      : periods.keys.firstOrNull ?? '';

  static List<DiscoveryFeed> parse(Object? input, {required bool chart}) {
    if (input is! List) return const [];
    final feeds = <DiscoveryFeed>[];
    final ids = <String>{};
    for (final row in input.whereType<Map<String, dynamic>>()) {
      final id = row['id'], title = row['title'];
      if (id is! String ||
          title is! String ||
          id.trim().isEmpty ||
          title.trim().isEmpty ||
          ids.contains(id.trim())) {
        continue;
      }
      final query = row['query'];
      if (!chart && query is String && query.trim().isNotEmpty) {
        feeds.add(DiscoveryFeed(
            id: id.trim(), title: title.trim(), query: query.trim()));
        ids.add(id.trim());
        continue;
      }
      final raw = row['action'];
      if (raw is! Map<String, dynamic> ||
          raw['path'] is! String ||
          (raw['pageSize'] != null && raw['pageSize'] is! num) ||
          (raw['maxPageSize'] != null && raw['maxPageSize'] is! num)) {
        continue;
      }
      final action = SourceRuleAction.fromJson(raw);
      final path = action.path;
      if (!path.startsWith('/') ||
          path.startsWith('//') ||
          path.contains(r'\') ||
          !const ['GET', 'POST'].contains(action.method)) {
        continue;
      }
      final periods = <String, String>{};
      if (path.contains('{period}')) {
        final options = row['periods'];
        if (!chart || options is! Map) continue;
        for (final entry in options.entries) {
          final label = entry.value;
          if (entry.key.toString().trim().isNotEmpty &&
              label is String &&
              label.trim().isNotEmpty) {
            periods[entry.key.toString()] = label.trim();
          }
        }
        if (periods.isEmpty) continue;
      }
      ids.add(id.trim());
      feeds.add(DiscoveryFeed(
          id: id.trim(),
          title: title.trim(),
          action: action,
          periods: periods,
          defaultPeriod: row['defaultPeriod']?.toString() ?? ''));
    }
    return feeds;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (query.isNotEmpty) 'query': query,
        if (action != null) 'action': action!.toJson(),
        if (periods.isNotEmpty) 'periods': periods,
        if (defaultPeriod.isNotEmpty) 'defaultPeriod': defaultPeriod,
      };
}

/// Declarative JSON parsing rule set attached to a `SourceManifest`.
class SourceRulesConfig {
  const SourceRulesConfig({
    this.responseFormat = 'json',
    this.statusField = '',
    this.successValues = const [],
    this.messageField = '',
    this.latest,
    this.showLatest = true,
    this.categories = const [],
    this.rankings = const [],
    this.search,
    this.detail,
    this.chapters,
    this.stream,
    this.collection,
    this.recent,
  });

  final String responseFormat;
  final String statusField;
  final List<String> successValues;
  final String messageField;
  final SourceRuleAction? latest;
  final bool showLatest;
  final List<DiscoveryFeed> categories, rankings;
  final SourceRuleAction? search;
  final SourceRuleAction? detail;
  final SourceRuleAction? chapters;
  final SourceRuleAction? stream;
  final SourceRuleAction? collection;
  final SourceRuleAction? recent;

  factory SourceRulesConfig.fromJson(Map<String, dynamic> json) {
    SourceRuleAction? parseAction(String key) {
      final raw = json[key];
      return raw is Map<String, dynamic>
          ? SourceRuleAction.fromJson(raw)
          : null;
    }

    final rawSuccess = json['successValues'];
    return SourceRulesConfig(
      responseFormat: (json['responseFormat'] ?? 'json').toString(),
      statusField: (json['statusField'] ?? '').toString(),
      successValues: rawSuccess is List
          ? rawSuccess.map((e) => e.toString()).toList()
          : const [],
      messageField: (json['messageField'] ?? '').toString(),
      latest: parseAction('latest'),
      showLatest: json['showLatest'] != false,
      categories: DiscoveryFeed.parse(json['categories'], chart: false),
      rankings: DiscoveryFeed.parse(json['rankings'], chart: true),
      search: parseAction('search'),
      detail: parseAction('detail'),
      chapters: parseAction('chapters'),
      stream: parseAction('stream'),
      collection: parseAction('collection'),
      recent: parseAction('recent'),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'responseFormat': responseFormat,
      'statusField': statusField,
      'successValues': successValues,
      'messageField': messageField,
      if (latest != null) 'latest': latest!.toJson(),
      if (!showLatest) 'showLatest': false,
      if (categories.isNotEmpty)
        'categories': categories.map((f) => f.toJson()).toList(),
      if (rankings.isNotEmpty)
        'rankings': rankings.map((f) => f.toJson()).toList(),
      if (search != null) 'search': search!.toJson(),
      if (detail != null) 'detail': detail!.toJson(),
      if (chapters != null) 'chapters': chapters!.toJson(),
      if (stream != null) 'stream': stream!.toJson(),
      if (collection != null) 'collection': collection!.toJson(),
      if (recent != null) 'recent': recent!.toJson(),
    };
  }
}

/// Manifest describing a single audio source inside a subscribed repo index.
class SourceManifest {
  const SourceManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.lang,
    required this.type,
    required this.description,
    this.baseUrl = '',
    this.author = '',
    this.iconUrl = '',
    this.nsfw = false,
    this.headers = const {},
    this.auth = const SourceAuthConfig(),
    this.playback,
    this.endpoints = const {},
    this.rules,
  });

  final String id;
  final String name;
  final String version;
  final String lang;
  final String type;
  final String description;
  final String baseUrl;
  final String author;
  final String iconUrl;
  final bool nsfw;
  final Map<String, String> headers;
  final SourceAuthConfig auth;
  final SourcePlaybackConfig? playback;
  final Map<String, String> endpoints;
  final SourceRulesConfig? rules;

  bool get supported => type == 'rss' || (type == 'api_json' && rules != null);
  bool get validId =>
      id != 'local-audio' && RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(id);

  factory SourceManifest.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    final rawAuth = json['auth'];
    final rawPlayback = json['playback'];
    final rawEndpoints = json['endpoints'];
    final rawRules = json['rules'];

    return SourceManifest(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      version: (json['version'] ?? '').toString(),
      lang: (json['lang'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      baseUrl: (json['baseUrl'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      iconUrl: (json['iconUrl'] ?? '').toString(),
      nsfw: json['nsfw'] == true,
      headers: rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      auth: rawAuth is Map<String, dynamic>
          ? SourceAuthConfig.fromJson(rawAuth)
          : const SourceAuthConfig(),
      playback: rawPlayback is Map<String, dynamic>
          ? SourcePlaybackConfig.fromJson(rawPlayback)
          : null,
      endpoints: rawEndpoints is Map
          ? rawEndpoints.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      rules: rawRules is Map<String, dynamic>
          ? SourceRulesConfig.fromJson(rawRules)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'version': version,
      'lang': lang,
      'type': type,
      'baseUrl': baseUrl,
      'description': description,
      'author': author,
      'iconUrl': iconUrl,
      'nsfw': nsfw,
      'headers': headers,
      'auth': auth.toJson(),
      if (playback != null) 'playback': playback!.toJson(),
      'endpoints': endpoints,
      if (rules != null) 'rules': rules!.toJson(),
    };
  }
}

/// Parsed subscribed source repository index (`index.min.json`).
class SourceRepoIndex {
  const SourceRepoIndex({
    required this.schemaVersion,
    required this.repoName,
    required this.repoUrl,
    required this.sources,
  });

  final int schemaVersion;
  final String repoName;
  final String repoUrl;
  final List<SourceManifest> sources;

  factory SourceRepoIndex.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'];
    return SourceRepoIndex(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      repoName: (json['repoName'] ?? '').toString(),
      repoUrl: (json['repoUrl'] ?? '').toString(),
      sources: rawSources is List
          ? rawSources
              .whereType<Map<String, dynamic>>()
              .map(SourceManifest.fromJson)
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': schemaVersion,
      'repoName': repoName,
      'repoUrl': repoUrl,
      'sources': sources.map((s) => s.toJson()).toList(),
    };
  }
}
