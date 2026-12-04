import 'package:flutter/material.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';

/// A compact tile that displays a single metric value with its label.
///
/// The tile has a tinted background derived from [color] and an optional
/// leading [icon]. Intended for dashboard-style summary grids.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.value,
    required this.label,
    required this.color,
    this.icon,
    this.customIcon,
  });

  /// The main numeric or textual value (e.g. "42", "98%").
  final String value;

  /// A short descriptor below the value (e.g. "Active buses").
  final String label;

  /// Semantic color used for the icon, value text, and tinted background.
  final Color color;

  /// Optional icon displayed above the value.
  final IconData? icon;

  /// Optional custom widget/image asset displayed above the value.
  final Widget? customIcon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (customIcon != null) ...[
            customIcon!,
            const SizedBox(height: AppSpacing.s8),
          ] else if (icon != null) ...[
            Icon(icon, color: color, size: 20),
            const SizedBox(height: AppSpacing.s8),
          ],
          Text(value, style: AppTextStyles.metricNumber.copyWith(color: color)),
          const SizedBox(height: AppSpacing.s4),
          Text(label, style: AppTextStyles.metricLabel),
        ],
      ),
    );
  }
}
