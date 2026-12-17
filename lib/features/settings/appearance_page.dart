import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';

class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('主题外观')),
      body: SafeArea(
        child: Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                const ArchiveSectionHeader(title: '主题模式'),
                const SizedBox(height: 12),
                GlassSegmentedControl<ThemeMode>(
                  selected: controller.themeMode,
                  onChanged: controller.setThemeMode,
                  segments: const [
                    GlassSegment(value: ThemeMode.system, label: '跟随系统'),
                    GlassSegment(
                        value: ThemeMode.light,
                        label: '浅色',
                        icon: CupertinoIcons.sun_max),
                    GlassSegment(
                        value: ThemeMode.dark,
                        label: '深色',
                        icon: CupertinoIcons.moon),
                  ],
                ),
                const SizedBox(height: 26),
                const ArchiveSectionHeader(title: '主题色'),
                const SizedBox(height: 12),
                ArchivePanel(
                    child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: LayoutBuilder(builder: (context, box) {
                    final width = MediaQuery.textScalerOf(context).scale(14);
                    final columns =
                        (box.maxWidth / (width * 4 + 24)).floor().clamp(1, 3);
                    return Wrap(runSpacing: 4, children: [
                      for (final preset in AppPalette.presets)
                        SizedBox(
                            width: box.maxWidth / columns,
                            child: _Swatch(
                              preset: preset,
                              selected: preset.seed == controller.accentSeed,
                              onTap: () =>
                                  controller.setAccentSeed(preset.seed),
                            )),
                    ]);
                  }),
                )),
              ],
            ),
          ),
        )),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(
      {required this.preset, required this.selected, required this.onTap});
  final AppAccentPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Container(
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        width: 2,
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent)),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: preset.color, shape: BoxShape.circle),
                  child: selected
                      ? const Icon(CupertinoIcons.check_mark,
                          size: 18, color: Colors.white)
                      : null,
                ),
              ),
              const SizedBox(height: 4),
              Text(preset.name,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400)),
            ]),
          ),
        ),
      );
}
