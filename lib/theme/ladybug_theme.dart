import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'ladybug_colors.dart';

/// Global ThemeData configuration for BugsDay Ladybug Dark Theme
class LadybugTheme {
  static ThemeData get darkTheme {
    final TextTheme baseTextTheme = GoogleFonts.plusJakartaSansTextTheme(ThemeData.dark().textTheme);

    return ThemeData.dark().copyWith(
      scaffoldBackgroundColor: LadybugColors.bgGradientStart,
      primaryColor: LadybugColors.btnGradientMid1,
      colorScheme: const ColorScheme.dark(
        primary: LadybugColors.btnGradientMid1,
        secondary: LadybugColors.textWarmCream,
        surface: LadybugColors.cardBackground,
        error: LadybugColors.textError,
      ),
      textTheme: baseTextTheme.apply(
        bodyColor: LadybugColors.textWhite,
        displayColor: LadybugColors.textWhite,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: LadybugColors.bgGradientStart,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: LadybugColors.textWhite),
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: LadybugColors.textWhite,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF121216),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: const TextStyle(color: LadybugColors.textCaption, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LadybugColors.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LadybugColors.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LadybugColors.btnGradientMid1, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: LadybugColors.textError),
        ),
      ),
    );
  }
}
