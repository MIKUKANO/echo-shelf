import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/app_controller.dart';
import '../../core/source/providers/declarative_api_provider.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import 'login_navigation.dart';

/// Uses the official login page for user interaction and authorization.
class SourceWebLoginPage extends StatefulWidget {
  const SourceWebLoginPage({
    super.key,
    required this.controller,
    required this.manifest,
    this.desktopMode = false,
    this.method,
  });

  final AppController controller;
  final SourceManifest manifest;
  final bool desktopMode;
  final String? method;

  @override
  State<SourceWebLoginPage> createState() => _SourceWebLoginPageState();
}

class _SourceWebLoginPageState extends State<SourceWebLoginPage>
    with WidgetsBindingObserver {
  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
  late final WebViewController _webController;
  final WebViewCookieManager _cookieManager = WebViewCookieManager();

  Timer? _pollTimer;
  bool _loading = true;
  bool _checking = false;
  bool _handoff = false;
  bool _launching = false;
  bool _paused = false;
  late bool _desktopMode = widget.desktopMode;
  late String? _method = widget.method;
  Uri? _page;
  int _generation = 0;
  String? _lastChecked;
  DateTime? _checkedAt;
  String? _statusBanner;
  bool get _lrts => widget.manifest.id == 'lrts';
  SourceAuthConfig get _auth => widget.manifest.auth;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _webController = WebViewController();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      await _webController.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _webController.setNavigationDelegate(NavigationDelegate(
        onPageStarted: (url) {
          _page = Uri.tryParse(url);
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: _pageReady,
        onNavigationRequest: _navigate,
        onWebResourceError: (error) {
          if (mounted && error.isForMainFrame == true) {
            setState(() => _loading = false);
          }
        },
      ));
      if (!mounted) return;
      await _reload();
      if (mounted && _auth.checkEndpoint.isNotEmpty) {
        _pollTimer =
            Timer.periodic(const Duration(seconds: 3), (_) => _check());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _statusBanner = '登录页加载失败，请重试';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    if (!_paused && _handoff) {
      _handoff = false;
      _lastChecked = null;
      unawaited(_check());
    }
  }

  Future<void> _reload() async {
    _generation++;
    _page = null;
    _lastChecked = null;
    final declared = _auth.loginUserAgent.trim();
    // Use the Android WebView UA on Android, including older iPhone manifests.
    await _webController.setUserAgent(_desktopMode
        ? _desktopUa
        : (_lrts || declared.isEmpty ? null : declared));
    final login = Uri.parse(_auth.loginUrl);
    if (_lrts &&
        (!LoginNavigation.isLrtsPage(login) ||
            Uri.tryParse(widget.manifest.baseUrl)?.origin != login.origin ||
            _auth.checkEndpoint != '/getUserInfo')) {
      throw StateError('登录地址不匹配');
    }
    if (mounted) await _webController.loadRequest(login);
  }

  Future<void> _pageReady(String url) async {
    if (!mounted) return;
    final page = Uri.tryParse(url);
    _page = page;
    setState(() => _loading = false);
    if (_lrts && LoginNavigation.isLrtsPage(page) && page?.path == '/login') {
      final label = switch (_method) {
        'qq' => 'QQ',
        'phone_sms' => '短信验证码',
        _ => '',
      };
      _method = null;
      // Select only the requested public login control. The site handles
      // consent, password fields, SMS and all subsequent user interaction.
      if (label.isNotEmpty) {
        try {
          await _webController.runJavaScript('''
            (() => {
              if (location.origin !== "https://m.lrts.me" || location.pathname !== "/login") return;
              const button = Array.from(document.querySelectorAll(".login-third__item"))
                .find(el => el.textContent.trim() === "$label" && el.getClientRects().length);
              if (button) button.click();
            })();
          ''');
        } catch (_) {
          // The official login form remains available if its markup changes.
        }
      }
    }
    if (LoginNavigation.isLrtsPage(page) && page?.path != '/login') {
      _lastChecked = null;
    }
    await _check();
  }

  Future<NavigationDecision> _navigate(NavigationRequest request) async {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.scheme == 'https' || (!_lrts && uri.scheme == 'http')) {
      if (request.isMainFrame &&
          (_auth.webView?.interceptRedirectHosts ?? const [])
              .any((host) => uri.host == host || uri.host.endsWith('.$host'))) {
        _lastChecked = null;
        unawaited(_check());
        return NavigationDecision.prevent;
      }
      return NavigationDecision.navigate;
    }
    if (_lrts &&
        !_desktopMode &&
        !_launching &&
        !_paused &&
        mounted &&
        LoginNavigation.canOpenQQ(_page, uri)) {
      _launching = true;
      _handoff = true;
      var opened = false;
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      } finally {
        _launching = false;
      }
      if (!opened && mounted) {
        _handoff = false;
        setState(() => _statusBanner = '未能打开 QQ，请使用短信或扫码登录');
      }
    }
    return NavigationDecision.prevent;
  }

  Future<void> _check({bool manual = false}) async {
    if (!mounted ||
        _checking ||
        _paused ||
        _page == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!manual && _auth.checkEndpoint.isEmpty) return;
    final generation = _generation;
    _checking = true;
    try {
      final login = Uri.parse(_auth.loginUrl);
      final base = Uri.parse(widget.manifest.baseUrl);
      if (login.scheme != 'https' || login.origin != base.origin) {
        throw StateError('登录站点不匹配');
      }
      // Never read the partner sign-in page or use its cookies.
      final cookies = await _cookieManager.getCookies(domain: base);
      final value = cookies
          .where((c) => c.name.isNotEmpty && c.value.isNotEmpty)
          .map((c) => '${c.name}=${c.value}')
          .join('; ');
      if (value.isEmpty) throw StateError('等待登录');
      if (!manual &&
          _lastChecked == value &&
          _checkedAt != null &&
          DateTime.now().difference(_checkedAt!) <
              const Duration(seconds: 20)) {
        return;
      }
      _lastChecked = value;
      _checkedAt = DateTime.now();
      final existing =
          await widget.controller.readSourceConfig(widget.manifest.id);
      final config = {...existing, 'cookie': value};
      await widget.controller
          .verifySourceCredentials(widget.manifest, config)
          .timeout(const Duration(seconds: 10));
      if (!mounted || generation != _generation || _paused) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      await widget.controller.saveSourceConfig(widget.manifest.id, config);
      if (mounted &&
          generation == _generation &&
          ModalRoute.of(context)?.isCurrent == true) {
        _pollTimer?.cancel();
        Navigator.of(context).pop(true);
      }
    } on SourceAuthExpiredException {
      if (manual && mounted) setState(() => _statusBanner = '请先完成登录');
    } catch (_) {
      if (manual && mounted) setState(() => _statusBanner = '尚未确认登录，请重试');
    } finally {
      _checking = false;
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
          code: _desktopMode ? 'DESKTOP · SCAN VIEW' : 'ACCOUNT',
        ),
        actions: [
          GlassIconChip(
            tooltip: _desktopMode ? '切换手机视图' : '切换桌面扫码视图',
            icon: _desktopMode
                ? CupertinoIcons.device_phone_portrait
                : CupertinoIcons.desktopcomputer,
            active: _desktopMode,
            onTap: () {
              setState(() {
                _desktopMode = !_desktopMode;
                _statusBanner = null;
              });
              _reload();
            },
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
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'back', child: Text('网页后退')),
              const PopupMenuItem(value: 'reload', child: Text('刷新页面')),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
              child: GlassPillButton(
                  label: '完成登录', onTap: () => _check(manual: true)))),
      body: Column(children: [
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
      ]),
    );
  }
}
