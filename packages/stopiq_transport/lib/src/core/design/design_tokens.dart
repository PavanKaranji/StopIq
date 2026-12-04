import 'package:flutter/material.dart';

/// Core color palette for the StopIQ design system.
///
/// All colors are defined as static constants. Use these tokens everywhere
/// instead of raw Color literals to ensure visual consistency.
class AppColorsDark {
  static const bgPrimary = Color(0xFF0B0F14);
  static const bgSecondary = Color(0xFF121821);
  static const bgElevated = Color(0xFF1A2330);
  static const divider = Color(0xFF2A3441);

  static const textPrimary = Color(0xFFF8FAFC);
  static const textSecondary = Color(0xFFCBD5E1);
  static const textMuted = Color(0xFF94A3B8);
  static const textDisabled = Color(0xFF64748B);
}

class AppColorsLight {
  static const bgPrimary = Color(0xFFFFFFFF);
  static const bgSecondary = Color(0xFFF8FAFC);
  static const bgElevated = Color(0xFFFFFFFF);
  static const divider = Color(0xFFE2E8F0);

  static const textPrimary = Color(0xFF0B0F14);
  static const textSecondary = Color(0xFF334155);
  static const textMuted = Color(0xFF475569);
  static const textDisabled = Color(0xFF64748B);
}

class AppColors {
  AppColors._();

  static bool isDark = true;

  static Color get bgPrimary =>
      isDark ? AppColorsDark.bgPrimary : AppColorsLight.bgPrimary;
  static Color get bgSecondary =>
      isDark ? AppColorsDark.bgSecondary : AppColorsLight.bgSecondary;
  static Color get bgElevated =>
      isDark ? AppColorsDark.bgElevated : AppColorsLight.bgElevated;
  static Color get divider =>
      isDark ? AppColorsDark.divider : AppColorsLight.divider;

  // Brand + status — unchanged from dark theme
  static const actionBackground = Color(0xFF047857);
  static const dangerBackground = Color(0xFFB91C1C);
  static const emerald = Color(0xFF10B981);
  static const emeraldHover = Color(0xFF34D399);
  static const emeraldPressed = Color(0xFF059669);
  static const success = Color(0xFF22C55E);
  static const arrivalAlert = Color(0xFFF59E0B);
  static const emergency = Color(0xFFEC4899);
  static const critical = Color(0xFFEF4444);
  static const info = Color(0xFF3B82F6);

  static Color get textPrimary =>
      isDark ? AppColorsDark.textPrimary : AppColorsLight.textPrimary;
  static Color get textSecondary =>
      isDark ? AppColorsDark.textSecondary : AppColorsLight.textSecondary;
  static Color get textMuted =>
      isDark ? AppColorsDark.textMuted : AppColorsLight.textMuted;
  static Color get textDisabled =>
      isDark ? AppColorsDark.textDisabled : AppColorsLight.textDisabled;

  // Status semantics (reuse tokens above)
  static Color get driverOnline => success;
  static Color get driverOffline => textDisabled;
  static Color get traffic => arrivalAlert;
  static Color get delayed => critical;
  static Color get reachedStop => emerald;
  static Color get emergencyStatus => emergency;
}

/// Strict 8-point spacing grid.
///
/// Every margin, padding, and gap in the app must use one of these values.
class AppSpacing {
  AppSpacing._();

  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s40 = 40;
  static const double s48 = 48;
  static const double s64 = 64;
}

/// Standard border-radius values for the design system.
class AppRadius {
  AppRadius._();

  static const double small = 12;
  static const double card = 18;
  static const double dialog = 24;
  static const double fab = 28;
}

/// Shared shadow definitions.
class AppShadows {
  AppShadows._();

  /// A subtle ambient shadow for elevated surfaces.
  static List<BoxShadow> get subtle => [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.12),
      blurRadius: 18,
      offset: Offset.zero,
    ),
  ];
}
