import 'package:flutter/material.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';

/// A compact pill-shaped label used to display status information.
///
/// The pill's background is a translucent tint of [color] and the text is
/// rendered in the same [color] with a semi-bold weight.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color});

  /// Display text shown inside the pill.
  final String label;

  /// Semantic color for both the tinted background and the label text.
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
