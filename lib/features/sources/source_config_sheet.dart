import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/models/quality_formatter.dart';
import '../../core/models/source_manifest.dart';
import '../../core/source/audio_source_provider.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/theme/glass_surface.dart';
import 'login_navigation.dart';
import 'native_login_form.dart';
import 'source_web_login_page.dart';

Future<bool> showSourceConfigSheet(
  BuildContext context,
  AppController controller,
  SourceManifest manifest,
) async {
  final values = await controller.readSourceConfig(manifest.id);
  if (!context.mounted) return false;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SourceConfig(controller, manifest, values),
  );
  return saved == true;
}

class _SourceConfig extends StatefulWidget {
  const _SourceConfig(this.controller, this.manifest, this.values);
  final AppController controller;
  final SourceManifest manifest;
  final Map<String, String> values;

  @override
  State<_SourceConfig> createState() => _SourceConfigState();
}

enum _Method { native, web, clipboard, manual }

class _SourceConfigState extends State<_SourceConfig> {
  AppController get controller => widget.controller;
  SourceManifest get manifest => widget.manifest;
  bool get _web =>
      manifest.auth.mode == 'web_login' && manifest.auth.loginUrl.isNotEmpty;
  bool get _native => manifest.nativeLogin != null;
  bool get _phone => manifest.nativeLogin?.phoneCode != null;
  bool get _hasSession => (_saved['cookie'] ?? '').isNotEmpty;
  late Map<String, String> _saved = widget.values;
  late final _fields = {
    for (final f in manifest.auth.fields)
      f.key: TextEditingController(text: _saved[f.key] ?? ''),
  };
  final _revealed = <String>{};
  late String _quality = controller.selectedSourceQuality(manifest);
  late bool _sync = _saved[AppController.syncProgressKey] == 'true';
  late bool _report = _saved[AppController.reportTimeKey] == 'true';
  late _Method _method = _native ? _Method.native : _Method.web;
  bool _useSms = false;
  bool _busy = false;
  String? _message;
  Map<String, String>? _profile;

  @override
  void initState() {
    super.initState();
    if (_hasSession && manifest.auth.checkEndpoint.isNotEmpty) _refresh();
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _replaceConfig(Map<String, String> config) {
    _saved = config;
    _sync = config[AppController.syncProgressKey] == 'true';
    _report = _sync && config[AppController.reportTimeKey] == 'true';
    for (final entry in _fields.entries) {
      entry.value.text = config[entry.key] ?? '';
    }
    _revealed.clear();
  }

  Future<void> _run(Future<void> Function() task, String error,
      {bool login = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await task();
    } catch (failure) {
      if (mounted) {
        _message = switch (failure) {
          SourceLoginFailure() => failure.message,
          TimeoutException() || TemporarySourceException() => '服务暂时不可用，请稍后重试',
          FormatException() when login => '登录接口返回格式不匹配，请更新音源或使用网页登录',
          _ => error,
        };
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() => _run(() async {
        _profile = null;
        _profile = await controller.checkSourceAuth(manifest);
      }, '暂时无法确认账号，请检查网络或重新登录');

  Future<void> _signIn(
          String account, String password, String ticket, String random) =>
      _run(() async {
        final profile = await controller.signInToSource(manifest,
            account: account,
            password: password,
            ticket: ticket,
            random: random);
        final values = await controller.readSourceConfig(manifest.id);
        if (!mounted) return;
        _replaceConfig(values);
        _profile = profile;
      }, '登录未通过，请核对账号和密码或稍后重试', login: true);

  Future<void> _requestPhoneCode(
      String phone, String ticket, String random) async {
    if (_busy) throw StateError('正在处理');
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await controller.requestSourcePhoneCode(manifest,
          phone: phone, ticket: ticket, random: random);
      if (mounted) _message = '验证码已发送，请查看短信';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInPhone(String phone, String code) => _run(() async {
        final profile = await controller.signInToSourceWithPhoneCode(manifest,
            phone: phone, code: code);
        final values = await controller.readSourceConfig(manifest.id);
        if (!mounted) return;
        _replaceConfig(values);
        _profile = profile;
      }, '短信登录未通过，请核对验证码或稍后重试', login: true);

  Future<void> _openWeb(bool desktop) async {
    FocusScope.of(context).unfocus();
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SourceWebLoginPage(
          controller: controller, manifest: manifest, desktopMode: desktop),
    ));
    if (!mounted || ok != true) return;
    final values = await controller.readSourceConfig(manifest.id);
    if (!mounted) return;
    _replaceConfig(values);
    await _refresh();
  }

  Future<void> _logout() => _run(() async {
        await controller.logoutSource(manifest);
        if (!mounted) return;
        _replaceConfig({});
        _method = _native ? _Method.native : _Method.web;
        _profile = null;
        _message = '已退出登录';
      }, '退出失败，请重试');

  Future<void> _save({bool clipboard = false}) => _run(() async {
        final values = <String, String>{
          ..._saved,
          if (!_web || _method == _Method.manual)
            for (final entry in _fields.entries)
              entry.key: entry.value.text.trim(),
          if (_quality.isNotEmpty) '_quality': _quality,
        };
        if (clipboard) {
          final data = await Clipboard.getData(Clipboard.kTextPlain);
          if (!mounted) return;
          final cookie =
              QualityDisplayFormatter.extractCookieFromText(data?.text ?? '');
          if (cookie.isEmpty) {
            _message = '剪贴板未检测到登录信息';
            return;
          }
          values['cookie'] = cookie;
        }
        if (manifest.auth.checkEndpoint.isNotEmpty &&
            (values['cookie'] ?? '').isNotEmpty &&
            values['cookie'] != _saved['cookie']) {
          _profile = await controller.verifySourceCredentials(manifest, values);
          if (!mounted) return;
        }
        if (_profile != null && manifest.supportsProgressSync) {
          values[AppController.syncProgressKey] = _sync.toString();
          values[AppController.reportTimeKey] = (_sync && _report).toString();
        }
        await controller.saveSourceConfig(manifest.id, values);
        if (!mounted) return;
        if (!clipboard) {
          Navigator.pop(context, true);
        } else {
          final saved = await controller.readSourceConfig(manifest.id);
          if (!mounted) return;
          _replaceConfig(saved);
          _message = '已保存登录信息';
        }
      }, '未能保存，请检查配置或重新登录');

  Widget _formField(SourceAuthField field) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: _fields[field.key],
          enabled: !_busy,
          obscureText: field.secret && !_revealed.contains(field.key),
          maxLines: field.secret ? 1 : 3,
          minLines: 1,
          decoration: InputDecoration(
            labelText: field.required ? '${field.label} *' : field.label,
            hintText: field.placeholder,
            filled: true,
            fillColor: ArchiveDesign.panelColor(context),
            border: const OutlineInputBorder(),
            suffixIcon: !field.secret
                ? null
                : IconButton(
                    onPressed: () => setState(() {
                      if (!_revealed.add(field.key)) {
                        _revealed.remove(field.key);
                      }
                    }),
                    icon: Icon(_revealed.contains(field.key)
                        ? CupertinoIcons.eye_slash
                        : CupertinoIcons.eye),
                  ),
          ),
        ),
      );

  Widget _partnerLogin() {
    final names = LoginNavigation.availablePartners(manifest.auth.methods,
        manifest.auth.webView?.allowExternalSchemes ?? const []);
    return TextButton.icon(
        icon: const Icon(CupertinoIcons.arrow_up_right_square, size: 17),
        label: Text(
            names.isEmpty ? '其他方式登录 · 官方授权页' : '${names.join('、')} · 官方授权页'),
        onPressed: _busy ? null : () => _openWeb(false));
  }

  Widget _login() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!_native) const ArchiveSectionHeader(title: '账号登录'),
        GlassSegmentedControl<_Method>(
          selected: _method,
          onChanged: (method) {
            if (!_busy) {
              setState(() {
                FocusScope.of(context).unfocus();
                _method = method;
                _message = null;
              });
            }
          },
          segments: [
            if (_native) const GlassSegment(value: _Method.native, label: '登录'),
            if (_web)
              GlassSegment(
                  value: _Method.web, label: _native ? '网页登录' : 'App 内登录'),
            if (!_native)
              const GlassSegment(value: _Method.clipboard, label: '剪贴板导入'),
            GlassSegment(
                value: _Method.manual, label: _native ? '手动导入' : '手动凭据'),
          ],
        ),
        const SizedBox(height: 12),
        if (_native)
          Offstage(
              offstage: _method != _Method.native,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_phone)
                      Row(children: [
                        Expanded(
                            child: Text(_useSms ? '短信登录' : '账号密码',
                                style:
                                    Theme.of(context).textTheme.titleMedium)),
                        TextButton.icon(
                            icon: const Icon(
                                CupertinoIcons.arrow_right_arrow_left,
                                size: 16),
                            onPressed: _busy
                                ? null
                                : () {
                                    FocusScope.of(context).unfocus();
                                    setState(() {
                                      _useSms = !_useSms;
                                      _message = null;
                                    });
                                  },
                            label: Text(_useSms ? '账号密码' : '短信登录')),
                      ]),
                    Offstage(
                        offstage: _useSms,
                        child: NativeLoginForm(
                            manifest: manifest,
                            busy: _busy,
                            onSubmit: _signIn)),
                    if (_phone)
                      Offstage(
                          offstage: !_useSms,
                          child: PhoneCodeLoginForm(
                              manifest: manifest,
                              busy: _busy,
                              onRequestCode: _requestPhoneCode,
                              onSubmit: _signInPhone)),
                    if (_web && manifest.auth.methods.contains('web_oauth'))
                      _partnerLogin(),
                  ])),
        if (_method == _Method.web &&
            manifest.auth.methods.contains('web_oauth'))
          const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('在音源登录页选择第三方账号，可用方式以页面实际显示为准。')),
        if (_method == _Method.web)
          Wrap(spacing: 8, runSpacing: 8, children: [
            GlassPillButton(
                label: _native ? '打开网页登录' : 'App 内直接登录',
                icon: CupertinoIcons.person_crop_circle,
                accent: true,
                onTap: _busy ? null : () => _openWeb(false)),
            GlassPillButton(
                label: '桌面扫码视图',
                icon: CupertinoIcons.qrcode,
                onTap: _busy ? null : () => _openWeb(true)),
          ]),
        if (_method == _Method.clipboard ||
            _native && _method == _Method.manual)
          GlassPillButton(
              label: '从剪贴板导入',
              icon: CupertinoIcons.doc_on_clipboard,
              onTap: _busy ? null : () => _save(clipboard: true)),
        if (_method == _Method.manual)
          for (final field in manifest.auth.fields) _formField(field),
      ]);

  Widget _account(Map<String, String> profile) {
    final items = QualityDisplayFormatter.formatUserInfoEntries(profile);
    final url = Uri.tryParse(profile['avatarUrl'] ?? '');
    final avatar = url != null &&
            url.scheme == 'https' &&
            url.host.isNotEmpty &&
            url.userInfo.isEmpty
        ? NetworkImage(url.toString())
        : null;
    return ArchivePanel(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              CircleAvatar(
                  radius: 24,
                  foregroundImage: avatar,
                  onForegroundImageError: avatar == null ? null : (_, __) {},
                  child: const Icon(CupertinoIcons.person_fill)),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(profile['nickname'] ?? '已登录',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium),
                    if (profile['userId'] != null)
                      Text('账号 ID  ${profile['userId']}',
                          style: AppTypography.caption(context)),
                  ])),
              IconButton(
                  tooltip: '刷新用户信息',
                  icon: const Icon(CupertinoIcons.refresh),
                  onPressed: _busy ? null : _refresh),
            ]),
            for (final item in items)
              if (!['昵称', '账号 ID', 'avatarUrl'].contains(item.label))
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      Text(item.label, style: AppTypography.caption(context)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(item.value, textAlign: TextAlign.end)),
                    ])),
            if (manifest.supportsProgressSync) ...[
              const Divider(height: 24),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('同步收听进度'),
                subtitle: const Text('打开书籍时读取云端记录，播放时同步章节和位置'),
                value: _sync,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                          _sync = value;
                          if (!value) _report = false;
                        }),
              ),
              if (_sync)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('上报收听时长'),
                  subtitle: const Text('随进度提交实际播放秒数，统计结果以音源为准'),
                  value: _report,
                  onChanged:
                      _busy ? null : (value) => setState(() => _report = value),
                ),
              if (_sync && controller.lastSyncResult(manifest.id) != null)
                Text(controller.lastSyncResult(manifest.id)!,
                    style: AppTypography.caption(context)),
            ],
          ],
        ));
  }

  @override
  Widget build(BuildContext context) {
    final playback = manifest.playback;
    final qualities = playback == null
        ? const <FormattedQuality>[]
        : QualityDisplayFormatter.formatAll(playback.qualities,
            fallbackFormat: playback.mediaFormat);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final simple = !_native &&
        !_web &&
        !_hasSession &&
        manifest.auth.fields.length <= 1 &&
        qualities.length < 2;
    final form = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_profile != null) _account(_profile!),
          if ((_web || _native) && _profile == null && !(_busy && _hasSession))
            _login(),
          if (!_web && !_native)
            for (final field in manifest.auth.fields) _formField(field),
          if (_message != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message!, style: AppTypography.caption(context))),
          if (_hasSession && manifest.auth.checkEndpoint.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  if (_profile == null)
                    GlassPillButton(
                        label: '重新检测', onTap: _busy ? null : _refresh),
                  GlassPillButton(
                      label: '退出登录',
                      icon: CupertinoIcons.square_arrow_left,
                      onTap: _busy ? null : _logout),
                ])),
          if (qualities.isNotEmpty) ...[
            const SizedBox(height: 18),
            const ArchiveSectionHeader(title: '音质'),
            const SizedBox(height: 10),
            _QualityTierSelector(
                qualities: qualities,
                selectedId: _quality,
                onSelect: (id) => setState(() => _quality = id)),
          ],
        ]);
    final actions = Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          GlassPillButton(
              label: '取消',
              onTap: _busy ? null : () => Navigator.pop(context, false)),
          GlassPillButton(
              label: '保存配置',
              icon: CupertinoIcons.checkmark_alt,
              accent: true,
              onTap: _busy ? null : () => _save()),
        ]);
    return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: LayoutBuilder(builder: (context, box) {
          final short = box.maxHeight < 470 || keyboard > 0;
          final initial = short
              ? .96
              : simple
                  ? (276 / box.maxHeight).clamp(.32, .60)
                  : .70;
          return DraggableScrollableSheet(
              expand: false,
              minChildSize: short
                  ? .62
                  : simple
                      ? (190 / box.maxHeight).clamp(.19, .42)
                      : .44,
              initialChildSize: initial,
              maxChildSize: short ? .98 : .79,
              snap: true,
              snapSizes: [initial],
              builder: (context, scroll) => GlassSurface(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  tintOpacity: .98,
                  child: SafeArea(
                      top: false,
                      child: Column(children: [
                        if (box.maxHeight > 180) ...[
                          SizedBox(
                              key: const ValueKey('source-config-grip'),
                              width: double.infinity,
                              height: 26,
                              child: Center(
                                  child: Container(
                                      width: 38,
                                      height: 4,
                                      decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outline
                                              .withValues(alpha: .48),
                                          borderRadius:
                                              BorderRadius.circular(4))))),
                          Row(children: [
                            Expanded(
                                child: ArchiveMasthead(
                                    title: manifest.name,
                                    code: '版本 ${manifest.version}')),
                            IconButton(
                                tooltip: '关闭音源配置',
                                icon: const Icon(
                                    CupertinoIcons.xmark_circle_fill,
                                    size: 24),
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                onPressed: () => Navigator.pop(context, false))
                          ]),
                          const SizedBox(height: 8),
                          const ArchiveRule(),
                        ],
                        Expanded(
                            child: SingleChildScrollView(
                                controller: scroll,
                                physics: const ClampingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics()),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      form,
                                      if (short) ...[
                                        const SizedBox(height: 14),
                                        actions
                                      ],
                                    ]))),
                        if (!short) ...[
                          const ArchiveRule(),
                          Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Align(
                                  alignment: Alignment.centerRight,
                                  child: actions))
                        ],
                      ]))));
        }));
  }
}

class _QualityTierSelector extends StatelessWidget {
  const _QualityTierSelector({
    required this.qualities,
    required this.selectedId,
    required this.onSelect,
  });

  final List<FormattedQuality> qualities;
  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return ArchivePanel(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(children: [
        for (final item in qualities) ...[
          if (item != qualities.first) const Divider(height: 1),
          Semantics(
            selected: item.option.id == selectedId,
            inMutuallyExclusiveGroup: true,
            button: true,
            child: InkWell(
              onTap: () => onSelect(item.option.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(children: [
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(
                            '${item.tierLabel}${item.requiresVip ? ' · VIP' : ''}',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(item.formatLabel,
                            style: AppTypography.caption(context)),
                      ])),
                  if (item.option.id == selectedId)
                    Icon(CupertinoIcons.check_mark,
                        size: 20, color: Theme.of(context).colorScheme.primary),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
