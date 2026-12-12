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
  static ThemeData get web => light.copyWith(
    scaffoldBackgroundColor: const Color(0xFFF5F7FB),
    colorScheme: light.colorScheme.copyWith(
      primary: const Color(0xFF3B5BDB),
      onPrimary: Colors.white,
      secondary: const Color(0xFF4F6DFF),
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: const Color(0xFF1F2937),
      onSurfaceVariant: const Color(0xFF6B7280),
      outlineVariant: const Color(0xFFE5E7EB),
      error: const Color(0xFFEF4444),
    ),
    appBarTheme: light.appBarTheme.copyWith(
      backgroundColor: Colors.white,
      foregroundColor: const Color(0xFF1E3A8A),
      toolbarHeight: 72,
      titleTextStyle: AppTextStyles.cardTitle.copyWith(
        color: const Color(0xFF1F2937),
      ),
      iconTheme: const IconThemeData(color: Color(0xFF3B5BDB)),
    ),
    cardTheme: light.cardTheme.copyWith(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: Color(0xFFE5E7EB)),
        borderRadius: BorderRadius.circular(12),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF3B5BDB),
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: AppTextStyles.button,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF3B5BDB),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    inputDecorationTheme: light.inputDecorationTheme.copyWith(
      fillColor: Colors.white,
      focusedBorder: OutlineInputBorder(
        borderSide: const BorderSide(color: Color(0xFF3B5BDB), width: 2),
        borderRadius: BorderRadius.circular(10),
      ),
    ),
  );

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
