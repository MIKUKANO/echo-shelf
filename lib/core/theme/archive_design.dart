import 'package:flutter/material.dart';

import 'tingyu_mark.dart';

/// Archive and milky-glass visual vocabulary inspired by mikufoxxx/Wenku8_Flutter.
abstract final class ArchiveDesign {
  static const Color background = Color(0xFFF2F6FB);
  static const Color surface = Color(0xFFF8FAFD);
  static const Color milk = Color(0xFFF8FCFF);
  static const Color ink = Color(0xFF171C23);
  static const Color muted = Color(0xFF515861);
  static const Color outline = Color(0xFFCED5DD);

  static const Color darkBackground = Color(0xFF16191F);
  static const Color darkSurface = Color(0xFF20242B);
  static const Color darkRaised = Color(0xFF2A3038);
  static const Color darkOutline = Color(0xFF393F48);
  static const Color darkInk = Color(0xFFF2F2F2);
  static const Color darkMuted = Color(0xFFB7B7B7);
  static const Color darkMilk = Color(0xFFF6F6F6);

  static const double panelRadius = 14.0;
  static const double coverRadius = 7.0;
  static const double dockRadius = 28.0;

  static Color glassTint(Brightness brightness, {double opacity = 0.84}) {
    if (brightness == Brightness.dark) {
      return Color.lerp(darkSurface, darkRaised, 0.45)!
          .withValues(alpha: opacity.clamp(0.0, 1.0));
    }
    return milk.withValues(alpha: opacity.clamp(0.0, 1.0));
  }

  static Color panelColor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? darkSurface
        : surface;
  }

  static Color appBarBackground(BuildContext context) {
    return Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.94);
  }

  static Color borderColor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? darkOutline
        : outline;
  }

  static TextStyle codeStyle(BuildContext context, {Color? color}) {
    final fallback =
        Theme.of(context).brightness == Brightness.dark ? darkMuted : muted;
    return TextStyle(
      fontSize: 10,
      height: 1.35,
      letterSpacing: 1.05,
      fontWeight: FontWeight.w500,
      color: color ?? fallback,
    );
  }
}

class ArchiveMasthead extends StatelessWidget {
  const ArchiveMasthead(
      {super.key, required this.title, this.code, this.brand = false});
  final String title;
  final String? code;
  final bool brand;
  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (brand) ...[
        const TingyuMark(),
        const SizedBox(width: 10),
      ],
      Flexible(
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 23,
                            height: 1.18,
                            fontWeight: FontWeight.w700,
                            color: ink)),
                    if (code?.isNotEmpty == true) ...[
                      const SizedBox(height: 3),
                      Text(code!, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ]))),
    ]);
  }
}

/// Small numbered label shared by the catalog and source manager.
class ArchiveIndexLine extends StatelessWidget {
  const ArchiveIndexLine(this.number, this.label, {super.key});
  final String number, label;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
        builder: (context, box) => Row(children: [
              ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: (box.maxWidth - 26).clamp(0.0, box.maxWidth)),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('$number  /  ',
                            style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.1,
                                color: colors.onSurfaceVariant)),
                        Text(label,
                            style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.1,
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w500))
                      ]))),
              const SizedBox(width: 10),
              Expanded(
                  child: Divider(
                      height: 1,
                      color: colors.outlineVariant.withValues(alpha: .65))),
              const SizedBox(width: 5),
              SizedBox.square(
                  dimension: 3,
                  child: ColoredBox(color: colors.onSurfaceVariant)),
            ]));
  }
}

class ArchiveSectionHeader extends StatelessWidget {
  const ArchiveSectionHeader({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 17, height: 1.35, fontWeight: FontWeight.w600))),
      if (trailing != null) trailing!,
    ]);
  }
}

/// A faint registration grid under the top of each archive page.
class ArchiveGrid extends CustomPainter {
  const ArchiveGrid(this.ink, this.top);
  final Color ink;
  final double top;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(24, top, size.width - 48, 250);
    final pen = Paint()
      ..strokeWidth = .65
      ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [ink.withValues(alpha: .036), ink.withValues(alpha: 0)])
          .createShader(rect);
    for (double x = 24; x <= rect.right; x += 48) {
      canvas.drawLine(Offset(x, top), Offset(x, rect.bottom), pen);
    }
    for (double y = top; y < rect.bottom; y += 48) {
      canvas.drawLine(Offset(24, y), Offset(rect.right, y), pen);
    }
    for (final p in [rect.topLeft, rect.topRight]) {
      canvas.drawLine(p - const Offset(3, 0), p + const Offset(3, 0),
          pen..strokeWidth = 1.3);
      canvas.drawLine(p - const Offset(0, 3), p + const Offset(0, 3), pen);
    }
  }

  @override
  bool shouldRepaint(ArchiveGrid oldDelegate) =>
      ink != oldDelegate.ink || top != oldDelegate.top;
}

/// Crisp archive hairline divider.
class ArchiveRule extends StatelessWidget {
  const ArchiveRule({super.key, this.indent = 0});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.8,
      indent: indent,
      color: ArchiveDesign.borderColor(context),
    );
  }
}

/// Crisp paper/ink panel with sharp 4px archive corners and subtle hairline border.
class ArchivePanel extends StatelessWidget {
  const ArchivePanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.color,
    this.borderColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(ArchiveDesign.panelRadius);
    final bg =
        color ?? ArchiveDesign.panelColor(context).withValues(alpha: .56);
    final border = borderColor ?? ArchiveDesign.borderColor(context);

    final content = Padding(padding: padding, child: child);

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: border, width: 0.8),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                borderRadius: radius,
                child: content,
              )
            : content,
      ),
    );
  }
}

/// Smooth multi-stop edge feathering beneath floating glass overlays without stacked blur seams.
class ProgressiveEdgeBlur extends StatelessWidget {
  const ProgressiveEdgeBlur({
    super.key,
    this.fromBottom = true,
    this.height = 148,
  });

  final bool fromBottom;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final begin = fromBottom ? Alignment.bottomCenter : Alignment.topCenter;
    final end = fromBottom ? Alignment.topCenter : Alignment.bottomCenter;

    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: begin,
              end: end,
              colors: [
                bg.withValues(alpha: 0.96),
                bg.withValues(alpha: 0.80),
                bg.withValues(alpha: 0.45),
                bg.withValues(alpha: 0.14),
                bg.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.30, 0.56, 0.80, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Backwards-compatible alias for [ProgressiveEdgeBlur].
typedef ScrollEdgeFade = ProgressiveEdgeBlur;
