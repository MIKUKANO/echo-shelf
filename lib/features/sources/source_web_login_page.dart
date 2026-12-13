import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/app_controller.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/theme/glass_surface.dart';

/// In-app WebView login page driven by [SourceManifest.auth] with external redirect blocking
/// and automatic credential detection.
class SourceWebLoginPage extends StatefulWidget {
  const SourceWebLoginPage({
    super.key,
    required this.controller,
    required this.manifest,
    this.desktopMode = false,
  });

  final AppController controller;
  final SourceManifest manifest;
  final bool desktopMode;

  @override
  State<SourceWebLoginPage> createState() => _SourceWebLoginPageState();
}

class _SourceWebLoginPageState extends State<SourceWebLoginPage> {
  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
  static const String _mobileUa =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

  late final WebViewController _webController;
  final WebViewCookieManager _cookieManager = WebViewCookieManager();

  Timer? _pollTimer;
  bool _loading = true;
  bool _finishing = false;
  late bool _desktopMode = widget.desktopMode;
  bool _allowExternalAppLaunch = false;
  String? _statusBanner;
  String _lastVerifiedCookie = '';

  SourceAuthConfig get _auth => widget.manifest.auth;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);

    _applyUserAgent();

    _webController.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (url) {
          if (mounted) setState(() => _loading = false);
          _injectInAppGuards();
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

    if (_auth.checkEndpoint.isNotEmpty) {
      _pollTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _silentProbeLogin(),
      );
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _applyUserAgent() async {
    if (_desktopMode) {
      await _webController.setUserAgent(_desktopUa);
      return;
    }
    final declared = _auth.loginUserAgent.trim();
    await _webController.setUserAgent(declared.isNotEmpty ? declared : _mobileUa);
  }

  Future<void> _injectInAppGuards() async {
    const script = '''
      (function() {
        try {
          window.open = function(url) {
            if (url && typeof url === 'string') {
              window.location.href = url;
            }
            return window;
          };
          var links = document.querySelectorAll('a[target="_blank"]');
          for (var i = 0; i < links.length; i++) {
            links[i].setAttribute('target', '_self');
          }
          document.addEventListener('click', function(e) {
            var a = e.target && e.target.closest ? e.target.closest('a') : null;
            if (a && a.href && !a.href.startsWith('http://') && !a.href.startsWith('https://')) {
              e.preventDefault();
            }
          }, true);
        } catch (e) {}
      })();
    ''';
    try {
      await _webController.runJavaScript(script);
    } catch (_) {
      // Ignore JS injection failures on restricted pages.
    }
  }

  NavigationDecision _handleNavigationRequest(NavigationRequest request) {
    final url = request.url;
    final uri = Uri.tryParse(url);
    final webCfg = _auth.webView;

    if (webCfg != null && uri != null) {
      for (final host in webCfg.interceptRedirectHosts) {
        if (uri.host == host || uri.host.endsWith('.$host')) {
          _captureCookiesAndFinish();
          return NavigationDecision.prevent;
        }
      }
    }

    if (uri != null && uri.scheme != 'http' && uri.scheme != 'https') {
      final isAllowedScheme = webCfg != null &&
          webCfg.allowExternalSchemes.any((scheme) => url.startsWith(scheme));
      if (_allowExternalAppLaunch && isAllowedScheme) {
        launchUrl(uri, mode: LaunchMode.externalApplication);
      } else if (mounted) {
        setState(() {
          _statusBanner = '已拦截外部跳转，请直接在当前页内完成登录（如扫码/手机号/账号密码）';
        });
      }
      return NavigationDecision.prevent;
    }

    return NavigationDecision.navigate;
  }

  void _maybeAutoFinish(String url) {
    if (_finishing) return;
    final patterns = _auth.webView?.successUrlPatterns ?? const [];
    for (final pattern in patterns) {
      if (pattern.isNotEmpty && url.contains(pattern)) {
        _captureCookiesAndFinish();
        return;
      }
    }
    _silentProbeLogin();
  }

  Future<String> _readCurrentCookieHeader() async {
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

    try {
      final jsRaw = await _webController
          .runJavaScriptReturningResult('document.cookie');
      final cleaned = jsRaw
          .toString()
          .replaceAll(RegExp(r'^"|"$'), '')
          .replaceAll(r'\"', '"')
          .trim();
      if (cleaned.isNotEmpty && cleaned != 'null') {
        for (final pair in cleaned.split(';')) {
          final idx = pair.indexOf('=');
          if (idx > 0) {
            final k = pair.substring(0, idx).trim();
            final v = pair.substring(idx + 1).trim();
            if (k.isNotEmpty && v.isNotEmpty) {
              cookieMap.putIfAbsent(k, () => v);
            }
          }
        }
      }
    } catch (_) {
      // Ignore JS evaluation failures.
    }

    return cookieMap.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> _silentProbeLogin() async {
    if (_finishing || _auth.checkEndpoint.isEmpty) return;
    final cookieHeader = await _readCurrentCookieHeader();
    if (cookieHeader.isEmpty || cookieHeader == _lastVerifiedCookie) return;
    _lastVerifiedCookie = cookieHeader;

    try {
      final existing =
          await widget.controller.readSourceConfig(widget.manifest.id);
      await widget.controller.verifySourceCredentials(
        widget.manifest,
        {
          ...existing,
          'cookie': cookieHeader,
        },
      );
      if (!mounted || _finishing) return;
      await _saveCookieAndClose(cookieHeader);
    } catch (_) {
      // Cookie present may still be pre-auth guest session; keep waiting quietly.
    }
  }

  Future<void> _captureCookiesAndFinish() async {
    if (_finishing) return;
    _finishing = true;

    try {
      final cookieHeader = await _readCurrentCookieHeader();
      if (cookieHeader.isEmpty) {
        _finishing = false;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂未检测到登录 Cookie，请先完成登录后再试')),
        );
        return;
      }
      await _saveCookieAndClose(cookieHeader);
    } catch (err) {
      _finishing = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提取登录凭据失败：$err')),
      );
    }
  }

  Future<void> _saveCookieAndClose(String cookieHeader) async {
    _finishing = true;
    _pollTimer?.cancel();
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
  }

  Future<void> _toggleDesktopMode() async {
    setState(() {
      _desktopMode = !_desktopMode;
      _statusBanner = _desktopMode
          ? '已切换至桌面扫码视图（部分平台在此视图支持网页二维码登录）'
          : '已切换回手机登录视图';
    });
    await _applyUserAgent();
    final loginUri = Uri.tryParse(_auth.loginUrl.trim());
    if (loginUri != null && loginUri.hasScheme) {
      await _webController.loadRequest(loginUri);
    }
  }

  Future<void> _clearAndReload() async {
    _lastVerifiedCookie = '';
    await _cookieManager.clearCookies();
    final loginUri = Uri.tryParse(_auth.loginUrl.trim());
    if (loginUri != null && loginUri.hasScheme) {
      await _webController.loadRequest(loginUri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ArchiveDesign.appBarBackground(context),
        surfaceTintColor: Colors.transparent,
        title: ArchiveMasthead(
          title: '${widget.manifest.name} · 登录',
          code: _desktopMode ? 'DESKTOP · SCAN VIEW' : 'IN-APP · LOCKED VIEW',
        ),
        actions: [
          GlassIconChip(
            tooltip: _desktopMode ? '切换手机视图' : '切换桌面扫码视图',
            icon: _desktopMode
                ? CupertinoIcons.device_phone_portrait
                : CupertinoIcons.desktopcomputer,
            active: _desktopMode,
            onTap: _toggleDesktopMode,
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: '登录选项',
            icon: const Icon(CupertinoIcons.ellipsis_circle),
            onSelected: (value) async {
              if (value == 'back') {
                if (await _webController.canGoBack()) {
                  await _webController.goBack();
                }
              } else if (value == 'reload') {
                await _webController.reload();
              } else if (value == 'clear') {
                await _clearAndReload();
              } else if (value == 'toggle_external') {
                setState(() {
                  _allowExternalAppLaunch = !_allowExternalAppLaunch;
                  _statusBanner = _allowExternalAppLaunch
                      ? '已允许按音源声明拉起第三方 App 登录（完成授权后切回即可）'
                      : '已重新开启防跳出保护，所有跳转仅留在 App 内';
                });
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'back', child: Text('网页后退')),
              const PopupMenuItem(value: 'reload', child: Text('刷新页面')),
              const PopupMenuItem(value: 'clear', child: Text('清空 Cookie 重载')),
              PopupMenuItem(
                value: 'toggle_external',
                child: Text(
                  _allowExternalAppLaunch
                      ? '关闭第三方 App 拉起（推荐）'
                      : '临时允许拉起 QQ 等 App 授权',
                ),
              ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              if (_statusBanner != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.shield_lefthalf_fill,
                        size: 15,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusBanner!,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => _statusBanner = null),
                        child: const Icon(CupertinoIcons.xmark, size: 14),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: WebViewWidget(controller: _webController),
              ),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: SafeArea(
              top: false,
              child: Center(
                child: GlassSurface(
                  borderRadius: const BorderRadius.all(Radius.circular(24)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '登录完成后自动回传，也可手动确认',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurface.withValues(alpha: 0.72),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GlassPillButton(
                        label: '完成登录',
                        icon: CupertinoIcons.checkmark_alt,
                        accent: true,
                        onTap: _captureCookiesAndFinish,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
