import 'dart:ui';

import 'package:flutter/material.dart';

/// Archive and milky-glass visual vocabulary inspired by mikufoxxx/Wenku8_Flutter.
abstract final class ArchiveDesign {
  static const Color background = Color(0xFFF4F3EF);
  static const Color surface = Color(0xFFFDFCFA);
  static const Color milk = Color(0xFFFEFDF8);
  static const Color ink = Color(0xFF1C1E1F);
  static const Color muted = Color(0xFF6B7073);
  static const Color outline = Color(0xFFDCD8CE);

  static const Color darkBackground = Color(0xFF191919);
  static const Color darkSurface = Color(0xFF242424);
  static const Color darkRaised = Color(0xFF2D2D2D);
  static const Color darkOutline = Color(0xFF3C3C3C);
  static const Color darkInk = Color(0xFFF2F2F2);
  static const Color darkMuted = Color(0xFFB7B7B7);
  static const Color darkMilk = Color(0xFFF6F6F6);

  static const double panelRadius = 4.0;
  static const double coverRadius = 3.5;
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

  static Color borderColor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? darkOutline
        : outline;
  }

  static TextStyle codeStyle(BuildContext context, {Color? color}) {
    final fallback = Theme.of(context).brightness == Brightness.dark
        ? darkMuted
        : muted;
    return TextStyle(
      fontFamily: 'monospace',
      fontSize: 9.5,
      height: 1.35,
      letterSpacing: 1.15,
      fontWeight: FontWeight.w500,
      color: color ?? fallback,
    );
  }
}

/// Editorial masthead combining a left registration bar, bold title, and monospace archive code.
class ArchiveMasthead extends StatelessWidget {
  const ArchiveMasthead({
    super.key,
    required this.title,
    required this.code,
  });

  final String title;
  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 2.5,
          height: 24,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: const BorderRadius.all(Radius.circular(1.5)),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (theme.textTheme.titleLarge ?? const TextStyle())
                        .copyWith(
                      fontSize: 22.5,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.65,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    code.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArchiveDesign.codeStyle(
                      context,
                      color: theme.colorScheme.primary.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Editorial section header with optional monospace archive index code and trailing control.
class ArchiveSectionHeader extends StatelessWidget {
  const ArchiveSectionHeader({
    super.key,
    required this.title,
    this.code,
    this.trailing,
  });

  final String title;
  final String? code;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (code != null && code!.isNotEmpty) ...[
                Text(
                  code!.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ArchiveDesign.codeStyle(
                    context,
                    color: theme.colorScheme.primary.withValues(alpha: 0.82),
                  ),
                ),
                const SizedBox(height: 2),
              ],
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (theme.textTheme.titleMedium ?? const TextStyle())
                    .copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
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
    final bg = color ?? ArchiveDesign.panelColor(context);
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

/// Progressive Gaussian blur and soft backdrop feathering beneath floating glass overlays.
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
    const sigmas = [9.0, 5.2, 2.4];

    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < sigmas.length; i++)
              Align(
                alignment: fromBottom
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: 1.0 - (i * 0.24),
                  widthFactor: 1.0,
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: sigmas[i],
                        sigmaY: sigmas[i],
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: begin,
                  end: end,
                  colors: [
                    bg.withValues(alpha: 0.94),
                    bg.withValues(alpha: 0.62),
                    bg.withValues(alpha: 0.18),
                    bg.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.42, 0.74, 1.0],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Backwards-compatible alias for [ProgressiveEdgeBlur].
typedef ScrollEdgeFade = ProgressiveEdgeBlur;
