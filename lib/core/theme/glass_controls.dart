import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'archive_design.dart';

/// Tactile jelly-press wrapper that compresses softly on pointer down and rebounds with a spring.
class JellyTapSurface extends StatefulWidget {
  const JellyTapSurface({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = const BorderRadius.all(
      Radius.circular(ArchiveDesign.panelRadius),
    ),
    this.pressedScale = 0.965,
    this.enableHaptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final double pressedScale;
  final bool enableHaptic;

  @override
  State<JellyTapSurface> createState() => _JellyTapSurfaceState();
}

class _JellyTapSurfaceState extends State<JellyTapSurface>
    with SingleTickerProviderStateMixin {
  static const SpringDescription _reboundSpring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 26.0,
  );

  late final AnimationController _scaleController =
      AnimationController.unbounded(vsync: this, value: 1.0);

  void _pressDown() {
    if (widget.onTap == null && widget.onLongPress == null) return;
    _scaleController.animateTo(
      widget.pressedScale,
      duration: const Duration(milliseconds: 95),
      curve: Curves.easeOutCubic,
    );
  }

  void _release() {
    if (!mounted) return;
    final simulation = SpringSimulation(
      _reboundSpring,
      _scaleController.value,
      1.0,
      0.0,
      tolerance: const Tolerance(distance: 0.002, velocity: 0.005),
    );
    _scaleController.animateWith(simulation);
  }

  @override
  void dispose() {
    _scaleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _pressDown() : null,
      onTapUp: enabled ? (_) => _release() : null,
      onTapCancel: enabled ? _release : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.enableHaptic) {
                HapticFeedback.selectionClick();
              }
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _scaleController,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleController.value.clamp(0.88, 1.06),
            child: child,
          );
        },
        child: ClipRRect(
          borderRadius: widget.borderRadius,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Segment option item for [GlassSegmentedControl].
class GlassSegment<T> {
  const GlassSegment({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Editorial milky-glass segmented selector with a sliding active lens pill.
class GlassSegmentedControl<T> extends StatelessWidget {
  const GlassSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.highlightSelected = false,
  });

  final List<GlassSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool highlightSelected;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeIndex =
        segments.indexWhere((s) => s.value == selected).clamp(0, segments.length - 1);

    final trackBg = isDark
        ? ArchiveDesign.darkSurface
        : ArchiveDesign.background;
    final pillColor = highlightSelected
        ? (isDark
            ? colorScheme.primary.withValues(alpha: 0.24)
            : Colors.white.withValues(alpha: 0.96))
        : (isDark ? ArchiveDesign.darkRaised : ArchiveDesign.surface);

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Container(
        height: 44,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: trackBg,
          borderRadius: const BorderRadius.all(
            Radius.circular(ArchiveDesign.panelRadius + 4),
          ),
          border: Border.all(
            color: ArchiveDesign.borderColor(context),
            width: 0.8,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segmentWidth = constraints.maxWidth / segments.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  left: activeIndex * segmentWidth,
                  top: 0,
                  bottom: 0,
                  width: segmentWidth,
                  child: Container(
                    decoration: BoxDecoration(
                      color: pillColor,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(ArchiveDesign.panelRadius + 2),
                      ),
                      border: Border.all(
                        color: highlightSelected
                            ? (isDark
                                ? colorScheme.primary.withValues(alpha: 0.38)
                                : Colors.black.withValues(alpha: 0.08))
                            : ArchiveDesign.borderColor(context),
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: isDark ? 0.18 : 0.04),
                          blurRadius: 6,
                          offset: const Offset(0, 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: segments.map((segment) {
                    final isSelected = segment.value == selected;
                    final fg = isSelected
                        ? (highlightSelected
                            ? colorScheme.primary
                            : colorScheme.onSurface)
                        : colorScheme.onSurface.withValues(alpha: 0.56);
                    return Expanded(
                      child: InkWell(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(ArchiveDesign.panelRadius + 2),
                        ),
                        onTap: () {
                          if (!isSelected) {
                            HapticFeedback.selectionClick();
                            onChanged(segment.value);
                          }
                        },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (segment.icon != null) ...[
                                  Icon(segment.icon, size: 15, color: fg),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    segment.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Compact milky-glass pill action button replacing default Material chips/buttons.
class GlassPillButton extends StatelessWidget {
  const GlassPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.accent = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool selected;
  final bool accent;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color bg;
    final Color fg;
    final Color border;

    if (accent) {
      bg = colorScheme.primary;
      fg = colorScheme.onPrimary;
      border = colorScheme.primary;
    } else if (selected) {
      bg = colorScheme.primary.withValues(alpha: isDark ? 0.26 : 0.14);
      fg = colorScheme.primary;
      border = colorScheme.primary.withValues(alpha: 0.45);
    } else {
      bg = isDark
          ? ArchiveDesign.darkSurface
          : ArchiveDesign.milk.withValues(alpha: 0.92);
      fg = colorScheme.onSurface.withValues(alpha: 0.82);
      border = ArchiveDesign.borderColor(context);
    }

    return JellyTapSurface(
      onTap: onTap,
      borderRadius: borderRadius,
      enableHaptic: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: borderRadius,
          border: Border.all(color: border, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: (selected || accent)
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact circular/rounded milky-glass icon button for overlay toolbars.
class GlassIconChip extends StatelessWidget {
  const GlassIconChip({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final button = JellyTapSurface(
      onTap: onTap,
      borderRadius: const BorderRadius.all(Radius.circular(18)),
      enableHaptic: true,
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? colorScheme.primary.withValues(alpha: isDark ? 0.25 : 0.14)
              : (isDark
                  ? ArchiveDesign.darkSurface.withValues(alpha: 0.9)
                  : ArchiveDesign.milk.withValues(alpha: 0.88)),
          borderRadius: const BorderRadius.all(Radius.circular(18)),
          border: Border.all(
            color: active
                ? colorScheme.primary.withValues(alpha: 0.4)
                : ArchiveDesign.borderColor(context),
            width: 0.8,
          ),
        ),
        child: Icon(
          icon,
          size: 18,
          color: active
              ? colorScheme.primary
              : colorScheme.onSurface.withValues(alpha: 0.8),
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}
