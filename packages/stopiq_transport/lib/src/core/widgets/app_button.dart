import 'package:flutter/material.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';

/// Visual style variants for [AppButton].
enum AppButtonVariant {
  /// Solid emerald background with white text.
  primary,

  /// Transparent background with emerald outline and text.
  secondary,

  /// Solid critical-red background with white text.
  danger,
}

/// A themed button that follows the StopIQ design system.
///
/// Supports three [AppButtonVariant]s, an optional leading [icon],
/// and a full-width mode via [isFullWidth].
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.icon,
    this.isFullWidth = false,
  });

  /// Button label text.
  final String label;

  /// Tap callback. Pass `null` to disable the button.
  final VoidCallback? onPressed;

  /// Visual variant (primary / secondary / danger).
  final AppButtonVariant variant;

  /// Optional leading icon displayed before the label.
  final IconData? icon;

  /// When `true` the button stretches to fill the available width.
  final bool isFullWidth;

  @override
  Widget build(BuildContext context) {
    switch (variant) {
      case AppButtonVariant.primary:
        return _buildElevated(
          backgroundColor: AppColors.actionBackground,
          foregroundColor: Colors.white,
        );
      case AppButtonVariant.secondary:
        return _buildOutlined();
      case AppButtonVariant.danger:
        return _buildElevated(
          backgroundColor: AppColors.dangerBackground,
          foregroundColor: Colors.white,
        );
    }
  }

  // ── Private builders ───────────────────────────────────────────────────

  Widget _buildElevated({
    required Color backgroundColor,
    required Color foregroundColor,
  }) {
    final style = ElevatedButton.styleFrom(
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      textStyle: AppTextStyles.button.copyWith(color: foregroundColor),
      minimumSize: Size(isFullWidth ? double.infinity : 0, AppSpacing.s48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
      elevation: 0,
    );

    if (icon != null) {
      return ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label),
        style: style,
      );
    }
    return ElevatedButton(
      onPressed: onPressed,
      style: style,
      child: Text(label),
    );
  }

  Widget _buildOutlined() {
    final style = OutlinedButton.styleFrom(
      foregroundColor: AppColors.isDark
          ? AppColors.emerald
          : AppColors.actionBackground,
      textStyle: AppTextStyles.button.copyWith(
        color: AppColors.isDark
            ? AppColors.emerald
            : AppColors.actionBackground,
      ),
      minimumSize: Size(isFullWidth ? double.infinity : 0, AppSpacing.s48),
      side: BorderSide(
        color: AppColors.isDark
            ? AppColors.emerald
            : AppColors.actionBackground,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
    );

    if (icon != null) {
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label),
        style: style,
      );
    }
    return OutlinedButton(
      onPressed: onPressed,
      style: style,
      child: Text(label),
    );
  }
}
