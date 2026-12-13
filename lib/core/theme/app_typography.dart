import 'package:flutter/material.dart';

/// Restrained editorial typography helpers.
class AppTypography {
  AppTypography._();

  static TextStyle pageTitle(BuildContext context) {
    final theme = Theme.of(context);
    return (theme.textTheme.headlineSmall ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: theme.colorScheme.onSurface,
    );
  }

  static TextStyle sectionTitle(BuildContext context) {
    final theme = Theme.of(context);
    return (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      color: theme.colorScheme.onSurface,
    );
  }

  static TextStyle mutedBody(BuildContext context) {
    final theme = Theme.of(context);
    return (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      height: 1.5,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
    );
  }

  static TextStyle caption(BuildContext context) {
    final theme = Theme.of(context);
    return (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
      color: theme.colorScheme.onSurface.withValues(alpha: 0.56),
    );
  }
}
