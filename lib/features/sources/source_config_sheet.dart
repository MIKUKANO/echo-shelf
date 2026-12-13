import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/source_manifest.dart';
import '../../core/theme/app_typography.dart';

/// Opens a bottom sheet to configure per-source credentials or custom parameters.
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

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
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
                  const SizedBox(height: 16),
                  if (manifest.auth.fields.isEmpty)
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
                            labelText:
                                field.required ? '${field.label} *' : field.label,
                            hintText: field.placeholder,
                            border: const OutlineInputBorder(
                              borderRadius: BorderRadius.all(Radius.circular(14)),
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
