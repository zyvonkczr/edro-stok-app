import 'package:flutter/material.dart';

class AppColors {
  static const primarySlate = Color(0xFF2C3E50); // AppBar & tombol utama
  static const headerSteel = Color(0xFF47647A); // Header tabel & aksen sekunder
  static const bgMinimal = Color(0xFFF8FAFC); // Latar belakang halaman
  static const surfaceWhite = Color(0xFFFFFFFF); // Card / baris normal
  static const saldoAwalTint = Color(0xFFF1F5F9); // Highlight halus baris saldo awal
  static const borderSoft = Color(0xFFE2E8F0); // Garis batas & divider
  static const textPrimary = Color(0xFF1E293B); // Teks utama
  static const textMuted = Color(0xFF64748B); // Teks pendukung / tanggal
}

class AppTheme {
  static ThemeData get lightTheme {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primarySlate,
      brightness: Brightness.light,
      primary: AppColors.primarySlate,
      secondary: AppColors.headerSteel,
      surface: AppColors.surfaceWhite,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: AppColors.bgMinimal,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.primarySlate,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.borderSoft,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceWhite,
        labelStyle: const TextStyle(color: AppColors.textMuted),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.borderSoft),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.headerSteel, width: 1.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          backgroundColor: AppColors.bgMinimal,
          side: const BorderSide(color: AppColors.borderSoft),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primarySlate,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }
}