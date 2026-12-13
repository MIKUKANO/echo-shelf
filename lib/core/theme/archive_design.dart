import 'package:flutter/material.dart';

/// Archive and milky-glass visual vocabulary inspired by mikufoxxx/Wenku8_Flutter.
abstract final class ArchiveDesign {
  static const Color background = Color(0xFFF4F3EF);
  static const Color surface = Color(0xFFFDFCFA);
  static const Color milk = Color(0xFFFEFDF8);
  static const Color ink = Color(0xFF1C1E1F);
  static const Color muted = Color(0xFF6B7073);
  static const Color outline = Color(0xFFE0DDD5);

  static const Color darkBackground = Color(0xFF191919);
  static const Color darkSurface = Color(0xFF242424);
  static const Color darkRaised = Color(0xFF2D2D2D);
  static const Color darkOutline = Color(0xFF3C3C3C);
  static const Color darkInk = Color(0xFFF2F2F2);
  static const Color darkMuted = Color(0xFFB7B7B7);
  static const Color darkMilk = Color(0xFFF6F6F6);

  static const double panelRadius = 8.0;
  static const double coverRadius = 4.0;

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
      letterSpacing: 1.05,
      fontWeight: FontWeight.w500,
      color: color ?? fallback,
    );
  }
}

/// Editorial masthead combining an archive monospace code tag with a crisp title.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          code.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ArchiveDesign.codeStyle(
            context,
            color: theme.colorScheme.primary.withValues(alpha: 0.86),
          ),
        ),
        const SizedBox(height: 1),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

/// Crisp paper/ink panel with subtle hairline border.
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

/// Soft vertical gradient feathering beneath floating glass overlays.
class ScrollEdgeFade extends StatelessWidget {
  const ScrollEdgeFade({
    super.key,
    this.fromBottom = true,
    this.height = 140,
  });

  final bool fromBottom;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: fromBottom ? Alignment.bottomCenter : Alignment.topCenter,
              end: fromBottom ? Alignment.topCenter : Alignment.bottomCenter,
              colors: [
                bg.withValues(alpha: 0.92),
                bg.withValues(alpha: 0.55),
                bg.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}
