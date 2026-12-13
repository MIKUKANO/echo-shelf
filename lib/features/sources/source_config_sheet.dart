import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/app_typography.dart';
import 'source_web_login_page.dart';

/// Opens a bottom sheet to configure per-source login, quality, or custom parameters.
Future<bool> showSourceConfigSheet(
  BuildContext context,
  AppController controller,
  SourceManifest manifest,
) async {
  final existing = await controller.readSourceConfig(manifest.id);
  if (!context.mounted) return false;

  final controllers = <String, TextEditingController>{
    for (final field in manifest.auth.fields)
      field.key: TextEditingController(text: existing[field.key] ?? ''),
  };
  final obscured = <String, bool>{
    for (final field in manifest.auth.fields) field.key: field.secret,
  };

  final playback = manifest.playback;
  var selectedQuality = (existing['_quality'] ?? playback?.defaultQuality ?? '')
      .trim();
  if (selectedQuality.isEmpty &&
      playback != null &&
      playback.qualities.isNotEmpty) {
    selectedQuality = playback.qualities.first.id;
  }

  Map<String, String>? userInfo;
  String? authStatusMessage;
  var checkingAuth = false;

  Future<void> runAuthCheck(
    BuildContext modalContext,
    StateSetter setModalState,
  ) async {
    if (manifest.auth.checkEndpoint.isEmpty) return;
    setModalState(() {
      checkingAuth = true;
      authStatusMessage = null;
    });
    try {
      final info = await controller.checkSourceAuth(manifest);
      if (!modalContext.mounted) return;
      setModalState(() {
        userInfo = info;
        authStatusMessage = info.isEmpty ? '登录态有效' : null;
        checkingAuth = false;
      });
    } catch (err) {
      if (!modalContext.mounted) return;
      setModalState(() {
        userInfo = null;
        authStatusMessage = '校验未通过：$err';
        checkingAuth = false;
      });
    }
  }

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          final colorScheme = Theme.of(context).colorScheme;
          final supportsWebLogin = manifest.auth.mode == 'web_login' &&
              manifest.auth.loginUrl.trim().isNotEmpty;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '配置 · ${manifest.name}',
                    style: AppTypography.sectionTitle(context),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    manifest.description,
                    style: AppTypography.mutedBody(context),
                  ),
                  if (supportsWebLogin) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () async {
                            final ok = await Navigator.of(context).push<bool>(
                              MaterialPageRoute<bool>(
                                builder: (_) => SourceWebLoginPage(
                                  controller: controller,
                                  manifest: manifest,
                                ),
                              ),
                            );
                            if (ok == true) {
                              final updated = await controller
                                  .readSourceConfig(manifest.id);
                              if (!context.mounted) return;
                              for (final entry in controllers.entries) {
                                entry.value.text = updated[entry.key] ?? '';
                              }
                              await runAuthCheck(context, setModalState);
                            }
                          },
                          icon: const Icon(Icons.login_rounded),
                          label: const Text('内置网页登录'),
                        ),
                        if (manifest.auth.checkEndpoint.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: checkingAuth
                                ? null
                                : () => runAuthCheck(context, setModalState),
                            icon: const Icon(Icons.verified_user_outlined),
                            label: Text(checkingAuth ? '检测中…' : '检测登录态'),
                          ),
                        TextButton.icon(
                          onPressed: () async {
                            await controller.logoutSource(manifest);
                            for (final c in controllers.values) {
                              c.clear();
                            }
                            setModalState(() {
                              userInfo = null;
                              authStatusMessage = '已清除本地登录凭据';
                            });
                          },
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('退出登录'),
                        ),
                      ],
                    ),
                  ],
                  if (userInfo != null && userInfo!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius:
                            const BorderRadius.all(Radius.circular(12)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '当前账号状态',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ...userInfo!.entries.map(
                            (e) => Text(
                              '${e.key}: ${e.value}',
                              style: AppTypography.caption(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (authStatusMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      authStatusMessage!,
                      style: AppTypography.caption(context),
                    ),
                  ],
                  if (playback != null && playback.qualities.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      '默认音质档位',
                      style: AppTypography.sectionTitle(context)
                          .copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: playback.qualities.map((q) {
                        final selected = q.id == selectedQuality;
                        return ChoiceChip(
                          label: Text(q.label),
                          selected: selected,
                          onSelected: (_) {
                            setModalState(() => selectedQuality = q.id);
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (manifest.auth.fields.isEmpty &&
                      (playback == null || playback.qualities.isEmpty))
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('该音源无需额外配置参数即可直接使用。'),
                    )
                  else
                    ...manifest.auth.fields.map((field) {
                      final isHidden = obscured[field.key] ?? false;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextField(
                          controller: controllers[field.key],
                          obscureText: isHidden,
                          maxLines: field.secret ? 1 : 3,
                          minLines: 1,
                          decoration: InputDecoration(
                            labelText: field.required
                                ? '${field.label} *'
                                : field.label,
                            hintText: field.placeholder,
                            border: const OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.all(Radius.circular(14)),
                            ),
                            suffixIcon: field.secret
                                ? IconButton(
                                    onPressed: () {
                                      setModalState(() {
                                        obscured[field.key] = !isHidden;
                                      });
                                    },
                                    icon: Icon(
                                      isHidden
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final values = <String, String>{
                            for (final entry in controllers.entries)
                              entry.key: entry.value.text.trim(),
                            if (selectedQuality.isNotEmpty)
                              '_quality': selectedQuality,
                          };
                          await controller.saveSourceConfig(manifest.id, values);
                          if (context.mounted) {
                            Navigator.of(context).pop(true);
                          }
                        },
                        child: const Text('保存配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  for (final c in controllers.values) {
    c.dispose();
  }
  return saved == true;
}
