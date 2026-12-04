import 'package:flutter/material.dart';

import 'app_text_styles.dart';
import 'design_tokens.dart';

/// Application-wide [ThemeData] built from design tokens.
///
/// Exports both [light] and [dark] themes matching Material 3 specifications.
class AppTheme {
  AppTheme._();

  static ThemeData get dark => _buildTheme(Brightness.dark);
  static ThemeData get light => _buildTheme(Brightness.light);

  static ThemeData _buildTheme(Brightness brightness) {
    // Set dynamic evaluation flag during construction
    AppColors.isDark = brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      brightness: brightness,
      scaffoldBackgroundColor: AppColors.bgPrimary,

      // ── Color Scheme ───────────────────────────────────────────────────
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: brightness == Brightness.dark
            ? AppColors.emerald
            : AppColors.actionBackground,
        onPrimary: brightness == Brightness.dark
            ? AppColorsDark.bgPrimary
            : Colors.white,
        secondary: AppColors.emerald,
        onSecondary: Colors.white,
        error: AppColors.critical,
        onError: Colors.white,
        surface: AppColors.bgSecondary,
        onSurface: AppColors.textPrimary,
        surfaceContainerHighest: AppColors.bgElevated,
        onSurfaceVariant: AppColors.textSecondary,
        outlineVariant: AppColors.divider,
      ),

      // ── AppBar ─────────────────────────────────────────────────────────
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.bgPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTextStyles.cardTitle,
        iconTheme: IconThemeData(color: AppColors.textPrimary),
      ),

      // ── Bottom Navigation ──────────────────────────────────────────────
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: AppColors.bgSecondary,
        selectedItemColor: AppColors.emerald,
        unselectedItemColor: AppColors.textDisabled,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: AppTextStyles.caption.copyWith(
          color: AppColors.emerald,
        ),
        unselectedLabelStyle: AppTextStyles.caption.copyWith(
          color: AppColors.textDisabled,
        ),
      ),

      // ── Cards ──────────────────────────────────────────────────────────
      cardTheme: CardThemeData(
        color: AppColors.bgSecondary,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: AppColors.divider, width: 1),
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        margin: EdgeInsets.zero,
      ),

      // ── Elevated Button ────────────────────────────────────────────────
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.actionBackground,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          minimumSize: const Size(0, 48),
          textStyle: AppTextStyles.button,
        ),
      ),

      // ── Outlined Button ────────────────────────────────────────────────
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.emerald,
          backgroundColor: Colors.transparent,
          side: BorderSide(color: AppColors.emerald),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          minimumSize: const Size(0, 48),
          textStyle: AppTextStyles.button,
        ),
      ),

      // ── Divider ────────────────────────────────────────────────────────
      dividerTheme: DividerThemeData(
        color: AppColors.divider,
        thickness: 1,
        space: 1,
      ),

      // ── Input Decoration ───────────────────────────────────────────────
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.bgElevated,
        border: OutlineInputBorder(
          borderSide: BorderSide(color: AppColors.divider),
          borderRadius: BorderRadius.circular(AppRadius.small),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: AppColors.divider),
          borderRadius: BorderRadius.circular(AppRadius.small),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: AppColors.emerald),
          borderRadius: BorderRadius.circular(AppRadius.small),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: AppTextStyles.body.copyWith(color: AppColors.textMuted),
      ),

      // ── Text Theme ─────────────────────────────────────────────────────
      textTheme: TextTheme(
        displayLarge: AppTextStyles.h1,
        headlineMedium: AppTextStyles.h2,
        titleMedium: AppTextStyles.cardTitle,
        bodyLarge: AppTextStyles.body,
        bodyMedium: AppTextStyles.bodyMedium,
        labelLarge: AppTextStyles.button,
        bodySmall: AppTextStyles.caption,
      ),
    );
  }
}
