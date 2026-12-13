import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/app_controller.dart';
import '../../core/models/source_manifest.dart';

/// Built-in WebView login page driven generically by `SourceManifest.auth.webView`.
class SourceWebLoginPage extends StatefulWidget {
  const SourceWebLoginPage({
    super.key,
    required this.controller,
    required this.manifest,
  });

  final AppController controller;
  final SourceManifest manifest;

  @override
  State<SourceWebLoginPage> createState() => _SourceWebLoginPageState();
}

class _SourceWebLoginPageState extends State<SourceWebLoginPage> {
  late final WebViewController _webController;
  final WebViewCookieManager _cookieManager = WebViewCookieManager();

  bool _loading = true;
  bool _finishing = false;

  SourceAuthConfig get _auth => widget.manifest.auth;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);

    if (_auth.loginUserAgent.trim().isNotEmpty) {
      _webController.setUserAgent(_auth.loginUserAgent.trim());
    }

    _webController.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (url) {
          if (mounted) setState(() => _loading = false);
          _maybeAutoFinish(url);
        },
        onUrlChange: (change) {
          final url = change.url;
          if (url != null) _maybeAutoFinish(url);
        },
        onNavigationRequest: _handleNavigationRequest,
      ),
    );

    final loginUri = Uri.tryParse(_auth.loginUrl.trim());
    if (loginUri != null && loginUri.hasScheme) {
      _webController.loadRequest(loginUri);
    }
  }

  NavigationDecision _handleNavigationRequest(NavigationRequest request) {
    final url = request.url;
    final uri = Uri.tryParse(url);
    final webCfg = _auth.webView;

    if (webCfg != null) {
      for (final scheme in webCfg.allowExternalSchemes) {
        if (url.startsWith(scheme)) {
          if (uri != null) {
            launchUrl(uri, mode: LaunchMode.externalApplication);
          }
          return NavigationDecision.prevent;
        }
      }

      if (uri != null) {
        for (final host in webCfg.interceptRedirectHosts) {
          if (uri.host == host || uri.host.endsWith('.$host')) {
            _captureCookiesAndFinish();
            return NavigationDecision.prevent;
          }
        }
      }
    }

    if (uri != null && uri.scheme != 'http' && uri.scheme != 'https') {
      launchUrl(uri, mode: LaunchMode.externalApplication);
      return NavigationDecision.prevent;
    }

    return NavigationDecision.navigate;
  }

  void _maybeAutoFinish(String url) {
    if (_finishing) return;
    final patterns = _auth.webView?.successUrlPatterns ?? const [];
    if (patterns.isEmpty) return;

    for (final pattern in patterns) {
      if (pattern.isNotEmpty && url.contains(pattern)) {
        _captureCookiesAndFinish();
        return;
      }
    }
  }

  Future<void> _captureCookiesAndFinish() async {
    if (_finishing) return;
    _finishing = true;

    try {
      final cookieMap = <String, String>{};
      final domains = _auth.webView?.cookieDomains ?? const [];
      final targetDomains = domains.isNotEmpty
          ? domains
          : [
              if (_auth.loginUrl.isNotEmpty) _auth.loginUrl,
              if (widget.manifest.baseUrl.isNotEmpty) widget.manifest.baseUrl,
            ];

      for (final domain in targetDomains) {
        final uri = Uri.tryParse(domain.trim());
        if (uri == null || !uri.hasScheme) continue;
        try {
          final cookies = await _cookieManager.getCookies(domain: uri);
          for (final c in cookies) {
            if (c.name.isNotEmpty && c.value.isNotEmpty) {
              cookieMap[c.name] = c.value;
            }
          }
        } catch (_) {
          // Continue trying remaining domains or JS fallback.
        }
      }

      var cookieHeader =
          cookieMap.entries.map((e) => '${e.key}=${e.value}').join('; ');

      if (cookieHeader.isEmpty) {
        try {
          final jsRaw = await _webController
              .runJavaScriptReturningResult('document.cookie');
          final cleaned = jsRaw
              .toString()
              .replaceAll(RegExp(r'^"|"$'), '')
              .replaceAll(r'\"', '"')
              .trim();
          if (cleaned.isNotEmpty && cleaned != 'null') {
            cookieHeader = cleaned;
          }
        } catch (_) {
          // Ignore JS evaluation errors.
        }
      }

      if (cookieHeader.isEmpty) {
        _finishing = false;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂未检测到登录 Cookie，请完成登录后再试')),
        );
        return;
      }

      final existing =
          await widget.controller.readSourceConfig(widget.manifest.id);
      await widget.controller.saveSourceConfig(
        widget.manifest.id,
        {
          ...existing,
          'cookie': cookieHeader,
        },
      );

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (err) {
      _finishing = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提取登录凭据失败：$err')),
      );
    }
  }

  Future<void> _clearAndReload() async {
    await _cookieManager.clearCookies();
    final loginUri = Uri.tryParse(_auth.loginUrl.trim());
    if (loginUri != null && loginUri.hasScheme) {
      await _webController.loadRequest(loginUri);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.manifest.name} · 登录'),
        actions: [
          IconButton(
            tooltip: '清理会话并重载',
            onPressed: _clearAndReload,
            icon: const Icon(Icons.cleaning_services_outlined),
          ),
          TextButton.icon(
            onPressed: _captureCookiesAndFinish,
            icon: const Icon(Icons.check_rounded),
            label: const Text('完成'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: WebViewWidget(controller: _webController),
          ),
        ],
      ),
    );
  }
}
