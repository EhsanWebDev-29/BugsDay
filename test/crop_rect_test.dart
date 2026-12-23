import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bugsday/screens/editor_screen.dart';

void main() {
  group('Crop Rectangle Validation & Clamping Tests', () {
    const Rect imageRect = Rect.fromLTWH(0, 0, 1000, 2000);
    const Rect default90Rect = Rect.fromLTRB(50, 100, 950, 1900);

    test('Null crop rect resets to default 90% crop rect', () {
      final Rect result = clampAndValidateCropRect(null, imageRect);
      expect(result, equals(default90Rect));
    });

    test('Empty or negative width/height rect resets to default 90% crop rect', () {
      const Rect zeroWidthRect = Rect.fromLTWH(100, 100, 0, 500);
      const Rect negativeHeightRect = Rect.fromLTWH(100, 100, 500, -100);

      expect(clampAndValidateCropRect(zeroWidthRect, imageRect), equals(default90Rect));
      expect(clampAndValidateCropRect(negativeHeightRect, imageRect), equals(default90Rect));
    });

    test('Rect with NaN or Infinity resets to default 90% crop rect', () {
      const Rect nanRect = Rect.fromLTRB(double.nan, 100, 500, 500);
      const Rect infRect = Rect.fromLTRB(0, double.infinity, 500, 500);

      expect(clampAndValidateCropRect(nanRect, imageRect), equals(default90Rect));
      expect(clampAndValidateCropRect(infRect, imageRect), equals(default90Rect));
    });

    test('Rect extending outside image boundary is clamped inside imageRect', () {
      const Rect outsideRect = Rect.fromLTRB(-100, -50, 1200, 2500);
      final Rect clamped = clampAndValidateCropRect(outsideRect, imageRect);

      expect(clamped.left, greaterThanOrEqualTo(imageRect.left));
      expect(clamped.top, greaterThanOrEqualTo(imageRect.top));
      expect(clamped.right, lessThanOrEqualTo(imageRect.right));
      expect(clamped.bottom, lessThanOrEqualTo(imageRect.bottom));
      expect(clamped, equals(imageRect));
    });

    test('Normal valid rect inside bounds is returned unchanged', () {
      const Rect validRect = Rect.fromLTRB(100, 200, 800, 1600);
      final Rect result = clampAndValidateCropRect(validRect, imageRect);
      expect(result, equals(validRect));
    });
  });
}
