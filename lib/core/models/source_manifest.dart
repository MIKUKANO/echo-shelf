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

/// Source-level authentication mode declaration.
class SourceAuthConfig {
  const SourceAuthConfig({
    this.mode = 'none',
    this.loginUrl = '',
    this.fields = const [],
  });

  final String mode;
  final String loginUrl;
  final List<SourceAuthField> fields;

  bool get requiresCredentials => mode != 'none';

  factory SourceAuthConfig.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    return SourceAuthConfig(
      mode: (json['mode'] ?? 'none').toString(),
      loginUrl: (json['loginUrl'] ?? '').toString(),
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
      'fields': fields.map((f) => f.toJson()).toList(),
    };
  }
}

/// Manifest describing a single audio source inside a Mihon-style repo index.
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
    this.auth = const SourceAuthConfig(),
    this.endpoints = const {},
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
  final SourceAuthConfig auth;
  final Map<String, String> endpoints;

  factory SourceManifest.fromJson(Map<String, dynamic> json) {
    final rawAuth = json['auth'];
    final rawEndpoints = json['endpoints'];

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
      auth: rawAuth is Map<String, dynamic>
          ? SourceAuthConfig.fromJson(rawAuth)
          : const SourceAuthConfig(),
      endpoints: rawEndpoints is Map
          ? rawEndpoints.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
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
      'auth': auth.toJson(),
      'endpoints': endpoints,
    };
  }
}

/// Parsed Mihon-style subscribed source repository index (`index.min.json`).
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
