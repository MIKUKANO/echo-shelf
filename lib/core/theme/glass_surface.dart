import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'archive_design.dart';

/// Milky frosted-glass container with a uniform tint.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding = const EdgeInsets.all(12),
    this.blurSigma = 22,
    this.tintOpacity = 0.84,
    this.borderWidth = 0.85,
    this.elevation = 24,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final double blurSigma;
  final double tintOpacity;
  final double borderWidth;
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
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: borderRadius,
              border: Border.all(color: border, width: borderWidth),
            ),
            child: child,
          ),
        ),
      ),
    );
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
  static const double _dockPadding = 6.0;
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
    if (details == null) {
      setState(() {
        _dragging = false;
        _dragPreviewIndex = null;
      });
      _animateToIndex(widget.currentIndex);
      return;
    }
    final targetIndex = (_dragPreviewIndex ?? _position.value.round()).clamp(
      0,
      widget.items.length - 1,
    );
    setState(() {
      _dragging = false;
      _dragPreviewIndex = null;
    });
    if (targetIndex != widget.currentIndex) {
      widget.onTap(targetIndex);
    } else {
      _animateToIndex(targetIndex);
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
    final highlighted = _dragPreviewIndex ?? widget.currentIndex;
    return MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SizedBox(
          width: 184 / 3 * widget.items.length + 2 * _dockPadding,
          height: 54,
          child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: ColoredBox(
                  color: ArchiveDesign.glassTint(Theme.of(context).brightness,
                      opacity: .77),
                  child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: _dockPadding),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: _handleDragStart,
                        onHorizontalDragUpdate: _handleDragUpdate,
                        onHorizontalDragEnd: _handleDragEnd,
                        onHorizontalDragCancel: () => _handleDragEnd(),
                        child: LayoutBuilder(builder: (context, box) {
                          _segmentWidth = box.maxWidth / widget.items.length;
                          return Stack(children: [
                            Row(children: [
                              for (int i = 0; i < widget.items.length; i++)
                                Expanded(
                                    child: _buildItem(context, i, highlighted)),
                            ]),
                            AnimatedBuilder(
                                animation:
                                    Listenable.merge([_position, _stretch]),
                                builder: (context, _) {
                                  final width = 12 + _stretch.value * 8;
                                  return Positioned(
                                      left: (_position.value + .5) *
                                              _segmentWidth -
                                          width / 2,
                                      bottom: 5,
                                      width: width,
                                      height: 1.8,
                                      child: IgnorePointer(
                                          child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                  color: colorScheme.primary,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          2)))));
                                }),
                          ]);
                        }),
                      )),
                ),
              )),
        ));
  }

  Widget _buildItem(BuildContext context, int index, int highlighted) {
    final colors = Theme.of(context).colorScheme;
    final item = widget.items[index];
    final active = index == highlighted;
    final fg =
        active ? colors.primary : colors.onSurface.withValues(alpha: .86);
    return Semantics(
        button: true,
        selected: index == widget.currentIndex,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onTap(index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                  isLabelVisible: item.hasBadge,
                  child: Icon(active ? item.activeIcon : item.icon,
                      size: 20, color: fg)),
              const SizedBox(height: 4),
              Text(item.label,
                  style: TextStyle(
                      fontSize: 11,
                      height: 1.15,
                      color: fg,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
              const SizedBox(height: 5),
            ],
          ),
        ));
  }
}
