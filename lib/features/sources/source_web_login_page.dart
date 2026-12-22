import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
  });

  final AppController controller;
  final SourceManifest manifest;
  final bool desktopMode;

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
  static const _appLogin = MethodChannel('com.echoshelf.echo_shelf/login');
  bool _handoff = false;
  bool _recheckOnReturn = false;
  bool _launching = false;
  bool _paused = false;
  late bool _desktopMode = widget.desktopMode;
  Uri? _page;
  int _generation = 0;
  String? _lastChecked;
  DateTime? _checkedAt;
  String? _statusBanner;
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
      if (_checking) {
        _recheckOnReturn = true;
      } else {
        unawaited(_check());
      }
    }
  }

  Future<void> _reload() async {
    _generation++;
    _page = null;
    _lastChecked = null;
    final declared = _auth.loginUserAgent.trim();
    await _webController.setUserAgent(
        _desktopMode ? _desktopUa : (declared.isEmpty ? null : declared));
    final login = Uri.parse(_auth.loginUrl);
    if (!LoginNavigation.sameSite(login, Uri.parse(widget.manifest.baseUrl))) {
      throw StateError('登录地址不匹配');
    }
    if (mounted) await _webController.loadRequest(login);
  }

  Future<void> _pageReady(String url) async {
    if (!mounted) return;
    final page = Uri.tryParse(url);
    _page = page;
    setState(() => _loading = false);
    if (LoginNavigation.sameSite(page, Uri.parse(widget.manifest.baseUrl)) &&
        page?.path != Uri.parse(_auth.loginUrl).path) {
      _lastChecked = null;
    }
    await _check();
  }

  Future<NavigationDecision> _navigate(NavigationRequest request) async {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.scheme == 'https') {
      if (request.isMainFrame &&
          (_auth.webView?.interceptRedirectHosts ?? const [])
              .any((host) => uri.host == host || uri.host.endsWith('.$host'))) {
        _lastChecked = null;
        unawaited(_check());
        return NavigationDecision.prevent;
      }
      return NavigationDecision.navigate;
    }
    if (!_desktopMode &&
        !_launching &&
        !_paused &&
        mounted &&
        LoginNavigation.canOpenExternal(
          page: _page,
          target: uri,
          base: Uri.parse(widget.manifest.baseUrl),
          mainFrame: request.isMainFrame,
          methods: _auth.methods,
          schemes: _auth.webView?.allowExternalSchemes ?? const [],
        )) {
      final partner = LoginNavigation.partner(uri.scheme)!;
      final name = LoginNavigation.partnerNames[partner]!;
      _launching = true;
      _handoff = true;
      var opened = false;
      try {
        opened = defaultTargetPlatform == TargetPlatform.android
            ? await _appLogin.invokeMethod<bool>('openPartner', {
                  'partner': partner,
                  'url': uri.toString(),
                }) ==
                true
            : await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      } finally {
        _launching = false;
      }
      if (!opened && mounted) {
        _handoff = false;
        setState(() => _statusBanner = '未能打开$name，请确认已安装或改用网页提供的其他方式');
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
      if (_recheckOnReturn && mounted) {
        _recheckOnReturn = false;
        _lastChecked = null;
        unawaited(_check());
      }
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
          code: _desktopMode ? '扫码登录' : null,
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
