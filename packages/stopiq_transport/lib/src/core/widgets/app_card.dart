import 'package:flutter/material.dart';

import 'package:stopiq_transport/src/core/design/design_tokens.dart';

/// A styled card container that follows the StopIQ design system.
///
/// Wraps [child] in a rounded container with the app's standard background,
/// border, and shadow. When [onTap] is provided the card becomes tappable
/// with a Material ink-splash effect.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding, this.onTap});

  /// The widget displayed inside the card.
  final Widget child;

  /// Inner padding. Defaults to `EdgeInsets.all(AppSpacing.s20)`.
  final EdgeInsetsGeometry? padding;

  /// Optional tap callback. When non-null the card receives ink-splash
  /// feedback.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final effectivePadding = padding ?? const EdgeInsets.all(AppSpacing.s20);
    final borderRadius = BorderRadius.circular(AppRadius.card);

    final decoration = BoxDecoration(
      color: AppColors.bgSecondary,
      border: Border.all(color: AppColors.divider),
      borderRadius: borderRadius,
      boxShadow: AppShadows.subtle,
    );

    final content = Padding(padding: effectivePadding, child: child);

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        child: Ink(
          decoration: decoration,
          child: InkWell(
            borderRadius: borderRadius,
            onTap: onTap,
            child: content,
          ),
        ),
      );
    }

    return Container(decoration: decoration, child: content);
  }
}
