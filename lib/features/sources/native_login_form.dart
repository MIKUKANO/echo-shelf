import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/models/source_manifest.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';

typedef _Verification = ({String ticket, String random});

class NativeLoginForm extends StatefulWidget {
  const NativeLoginForm({
    super.key,
    required this.manifest,
    required this.busy,
    required this.onSubmit,
  });

  final SourceManifest manifest;
  final bool busy;
  final Future<void> Function(
      String account, String password, String ticket, String random) onSubmit;

  @override
  State<NativeLoginForm> createState() => _NativeLoginFormState();
}

class _NativeLoginFormState extends State<NativeLoginForm> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  bool _agreed = false, _obscure = true, _verifying = false;
  String? _error;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_verifying || widget.busy) return;
    if (_account.text.trim().isEmpty || _password.text.isEmpty || !_agreed) {
      setState(() => _error = !_agreed ? '请先阅读并同意协议' : '请输入账号和密码');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final proof = await Navigator.of(context).push<_Verification>(
          MaterialPageRoute(
              builder: (_) => _Challenge(manifest: widget.manifest)));
      if (proof == null || !mounted) return;
      final password = _password.text;
      _password.clear();
      await widget.onSubmit(
          _account.text.trim(), password, proof.ticket, proof.random);
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Widget _link(String text, String url) => TextButton(
        style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4)),
        onPressed: () async {
          try {
            if (await launchUrl(Uri.parse(url),
                mode: LaunchMode.externalApplication)) {
              return;
            }
          } catch (_) {
            // Keep the form usable when no browser is installed.
          }
          if (mounted) setState(() => _error = '无法打开协议，请使用网页登录');
        },
        child: Text(text),
      );

  @override
  Widget build(BuildContext context) {
    final native = widget.manifest.nativeLogin!;
    final busy = widget.busy || _verifying;
    return ArchivePanel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('登录到 ${Uri.parse(widget.manifest.baseUrl).origin}',
            style: AppTypography.caption(context)),
        TextField(
          enabled: !busy,
          controller: _account,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          decoration: const InputDecoration(
              labelText: '手机号或邮箱', prefixIcon: Icon(CupertinoIcons.person)),
        ),
        TextField(
          enabled: !busy,
          controller: _password,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _login(),
          decoration: InputDecoration(
              labelText: '密码',
              prefixIcon: const Icon(CupertinoIcons.lock),
              suffixIcon: IconButton(
                tooltip: _obscure ? '显示密码' : '隐藏密码',
                icon: Icon(
                    _obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash),
                onPressed: () => setState(() => _obscure = !_obscure),
              )),
        ),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          Checkbox(
              value: _agreed,
              semanticLabel: '已阅读并同意',
              onChanged: busy
                  ? null
                  : (value) => setState(() => _agreed = value == true)),
          Text('同意', style: AppTypography.caption(context)),
          _link('用户协议', native.termsUrl),
          Text('和', style: AppTypography.caption(context)),
          _link('隐私政策', native.privacyUrl),
        ]),
        if (_error != null)
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        GlassPillButton(
            label: busy ? '正在验证…' : '验证并登录',
            accent: true,
            icon: CupertinoIcons.checkmark_shield,
            onTap: busy ? null : _login),
      ]),
    );
  }
}

/// Only the interactive challenge runs here. The form and POST are native.
class _Challenge extends StatefulWidget {
  const _Challenge({required this.manifest});
  final SourceManifest manifest;

  @override
  State<_Challenge> createState() => _ChallengeState();
}

class _ChallengeState extends State<_Challenge> {
  late final WebViewController _web;
  Timer? _timer;
  bool _failed = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController();
    unawaited(_start());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _fail() {
    if (!mounted || _done) return;
    _done = true;
    setState(() => _failed = true);
  }

  void _complete(JavaScriptMessage event) {
    if (!mounted || _done || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      final result = jsonDecode(event.message) as Map;
      if (result['ret'] == 2) {
        _done = true;
        Navigator.pop(context);
        return;
      }
      final ticket = result['ticket'], random = result['randstr'];
      if (result['ret'] == 0 &&
          ticket is String &&
          ticket.isNotEmpty &&
          random is String &&
          random.isNotEmpty) {
        _done = true;
        Navigator.of(context)
            .pop<_Verification>((ticket: ticket, random: random));
        return;
      }
    } catch (_) {
      // Fail closed on invalid callbacks.
    }
    _fail();
  }

  Future<void> _start() async {
    final appId = widget.manifest.nativeLogin!.captchaAppId;
    _timer = Timer(const Duration(minutes: 2), _fail);
    try {
      await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _web.addJavaScriptChannel('HumanCheck',
          onMessageReceived: _complete);
      await _web.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) => request.isMainFrame
            ? NavigationDecision.prevent
            : NavigationDecision.navigate,
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _fail();
        },
      ));
      if (!mounted) return;
      await _web.loadHtmlString('''
<!doctype html>
<html lang="zh"><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="text-align:center;padding-top:20vh;color:#666">正在加载安全验证…
<script src="https://turing.captcha.qcloud.com/TJCaptcha.js"></script>
<script>
try {
  const challenge = new TencentCaptcha('$appId', function (result) {
    HumanCheck.postMessage(JSON.stringify({
      ret: result.ret, ticket: result.ticket, randstr: result.randstr
    }));
  }, {needFeedBack:false});
  challenge.show();
} catch (_) { HumanCheck.postMessage('{}'); }
</script></body></html>''', baseUrl: widget.manifest.auth.loginUrl);
    } catch (_) {
      _fail();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('安全验证')),
        body: _failed
            ? Center(
                child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('验证未完成，返回重试或使用网页登录')))
            : SafeArea(child: WebViewWidget(controller: _web)),
      );
}
