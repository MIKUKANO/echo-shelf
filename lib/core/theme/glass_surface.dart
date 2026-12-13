import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'archive_design.dart';

/// Milky frosted-glass container with specular rim highlight and subtle optical depth.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding = const EdgeInsets.all(12),
    this.blurSigma = 22,
    this.tintOpacity = 0.84,
    this.borderWidth = 0.85,
    this.specularOpacity = 0.42,
    this.elevation = 24,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final double blurSigma;
  final double tintOpacity;
  final double borderWidth;
  final double specularOpacity;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final tint = ArchiveDesign.glassTint(brightness, opacity: tintOpacity);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.08);

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.38 : 0.09),
            blurRadius: elevation,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: CustomPaint(
            foregroundPainter: _GlassSpecularPainter(
              borderRadius: borderRadius,
              isDark: isDark,
              specularOpacity: specularOpacity,
            ),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: borderRadius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [
                          Colors.white.withValues(alpha: 0.06),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.10),
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.52),
                          tint.withValues(alpha: 0.12),
                          Colors.black.withValues(alpha: 0.02),
                        ],
                ),
                border: Border.all(color: border, width: borderWidth),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassSpecularPainter extends CustomPainter {
  const _GlassSpecularPainter({
    required this.borderRadius,
    required this.isDark,
    required this.specularOpacity,
  });

  final BorderRadius borderRadius;
  final bool isDark;
  final double specularOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rrect = borderRadius.toRRect(Offset.zero & size);
    final rect = rrect.outerRect;
    final highlightColor = Colors.white.withValues(
      alpha: (isDark ? 0.22 : specularOpacity).clamp(0.0, 1.0),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          highlightColor,
          highlightColor.withValues(alpha: 0.08),
          Colors.transparent,
        ],
        stops: const [0.0, 0.42, 0.85],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(0.5), paint);
  }

  @override
  bool shouldRepaint(covariant _GlassSpecularPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.isDark != isDark ||
        oldDelegate.specularOpacity != specularOpacity;
  }
}

class GlassDockItem {
  const GlassDockItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.hasBadge = false,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool hasBadge;
}

/// Centered spring-physics floating liquid-glass navigation capsule with drag-to-switch support.
class GlassDock extends StatefulWidget {
  const GlassDock({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<GlassDockItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  State<GlassDock> createState() => _GlassDockState();
}

class _GlassDockState extends State<GlassDock> with TickerProviderStateMixin {
  static const double _dockPadding = 5.0;
  static const SpringDescription _slideSpring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 30.0,
  );
  static const Tolerance _springTolerance = Tolerance(
    distance: 0.002,
    velocity: 0.005,
  );

  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.currentIndex.toDouble(),
  );
  late final AnimationController _stretch = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );

  bool _dragging = false;
  int? _dragPreviewIndex;
  double _segmentWidth = 72.0;

  @override
  void didUpdateWidget(covariant GlassDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && widget.currentIndex != oldWidget.currentIndex) {
      _animateToIndex(widget.currentIndex);
    }
  }

  void _animateToIndex(int index) {
    final target = index.toDouble().clamp(
          0.0,
          (widget.items.length - 1).toDouble(),
        );
    final sim = SpringSimulation(
      _slideSpring,
      _position.value,
      target,
      0.0,
      tolerance: _springTolerance,
    );
    _position.animateWith(sim);
    _stretch.animateTo(
      0.0,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleDragStart(DragStartDetails details) {
    if (widget.items.isEmpty) return;
    setState(() {
      _dragging = true;
      _dragPreviewIndex = _position.value.round().clamp(
            0,
            widget.items.length - 1,
          );
    });
    _stretch.animateTo(
      1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _segmentWidth <= 0 || widget.items.isEmpty) return;
    final nextPos = (_position.value + details.delta.dx / _segmentWidth).clamp(
      0.0,
      (widget.items.length - 1).toDouble(),
    );
    _position.value = nextPos;
    final nextIdx = nextPos.round().clamp(0, widget.items.length - 1);
    if (nextIdx != _dragPreviewIndex) {
      HapticFeedback.selectionClick();
      setState(() {
        _dragPreviewIndex = nextIdx;
      });
    }
  }

  void _handleDragEnd([DragEndDetails? details]) {
    if (!_dragging) return;
    final targetIndex = (_dragPreviewIndex ?? _position.value.round()).clamp(
      0,
      widget.items.length - 1,
    );
    setState(() {
      _dragging = false;
      _dragPreviewIndex = null;
    });
    _animateToIndex(targetIndex);
    if (targetIndex != widget.currentIndex) {
      widget.onTap(targetIndex);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _stretch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlightedIndex = _dragPreviewIndex ?? widget.currentIndex;

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 336),
        child: GlassSurface(
          borderRadius: const BorderRadius.all(
            Radius.circular(ArchiveDesign.dockRadius),
          ),
          padding: const EdgeInsets.all(_dockPadding),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: _handleDragStart,
            onHorizontalDragUpdate: _handleDragUpdate,
            onHorizontalDragEnd: _handleDragEnd,
            onHorizontalDragCancel: () => _handleDragEnd(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                _segmentWidth = constraints.maxWidth / widget.items.length;

                return SizedBox(
                  height: 52,
                  child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedBuilder(
                      animation: Listenable.merge([_position, _stretch]),
                      builder: (context, _) {
                        final maxPos = (widget.items.length - 1).toDouble();
                        final pos = _position.value.clamp(0.0, maxPos);
                        final stretchFactor = _stretch.value.clamp(0.0, 1.0);
                        final extraWidth = stretchFactor * 5.0;
                        final left =
                            (pos * _segmentWidth - extraWidth * 0.5).clamp(
                          0.0,
                          (constraints.maxWidth - _segmentWidth).clamp(
                            0.0,
                            double.infinity,
                          ),
                        );

                        return Positioned(
                          left: left,
                          top: stretchFactor * -1.0,
                          bottom: stretchFactor * -1.0,
                          width: (_segmentWidth + extraWidth).clamp(
                            0.0,
                            constraints.maxWidth,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(23),
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: isDark
                                    ? [
                                        colorScheme.primary
                                            .withValues(alpha: 0.30),
                                        colorScheme.primary
                                            .withValues(alpha: 0.18),
                                      ]
                                    : [
                                        Colors.white.withValues(alpha: 0.96),
                                        colorScheme.primary
                                            .withValues(alpha: 0.14),
                                      ],
                              ),
                              border: Border.all(
                                color: isDark
                                    ? colorScheme.primary
                                        .withValues(alpha: 0.44)
                                    : Colors.white.withValues(alpha: 0.9),
                                width: 0.9,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.28 : 0.08,
                                  ),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    Row(
                      children: List.generate(widget.items.length, (index) {
                        final item = widget.items[index];
                        final selected = index == highlightedIndex;
                        final foreground = selected
                            ? colorScheme.primary
                            : colorScheme.onSurface.withValues(alpha: 0.64);

                        return Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _animateToIndex(index);
                              widget.onTap(index);
                            },
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      AnimatedScale(
                                        scale: selected ? 1.08 : 1.0,
                                        duration:
                                            const Duration(milliseconds: 180),
                                        curve: Curves.easeOutCubic,
                                        child: Icon(
                                          selected
                                              ? item.activeIcon
                                              : item.icon,
                                          size: 20,
                                          color: foreground,
                                        ),
                                      ),
                                      if (item.hasBadge)
                                        Positioned(
                                          right: -4,
                                          top: -2,
                                          child: Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: colorScheme.primary,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: isDark
                                                    ? ArchiveDesign.darkSurface
                                                    : ArchiveDesign.milk,
                                                width: 1.2,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: foreground,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
    );
  }
}
