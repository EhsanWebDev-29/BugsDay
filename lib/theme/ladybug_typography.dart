import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'ladybug_colors.dart';

/// Typography hierarchy for Ladybug Theme using Plus Jakarta Sans
class LadybugTypography {
  static TextStyle get titleLarge => GoogleFonts.plusJakartaSans(
        fontSize: 26,
        fontWeight: FontWeight.bold,
        color: LadybugColors.textWhite,
        letterSpacing: -0.5,
      );

  static TextStyle get titleMedium => GoogleFonts.plusJakartaSans(
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: LadybugColors.textWhite,
      );

  static TextStyle get sectionHeading => GoogleFonts.plusJakartaSans(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: LadybugColors.textWarmCream,
      );

  static TextStyle get bodyBold => GoogleFonts.plusJakartaSans(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: LadybugColors.textWhite,
      );

  static TextStyle get bodyRegular => GoogleFonts.plusJakartaSans(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: LadybugColors.textWhite,
      );

  static TextStyle get caption => GoogleFonts.plusJakartaSans(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: LadybugColors.textCaption,
      );

  static TextStyle get buttonText => GoogleFonts.plusJakartaSans(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: LadybugColors.textWhite,
        letterSpacing: 0.2,
      );
}
