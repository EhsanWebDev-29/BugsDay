import 'package:flutter_test/flutter_test.dart';
import 'package:bugsday/screens/editor_screen.dart';
import 'package:bugsday/config/app_config.dart';

void main() {
  group('Description Word Counter Tests', () {
    test('Empty string returns 0 words', () {
      expect(countWords(''), equals(0));
    });

    test('Spaces, tabs, and newlines only return 0 words', () {
      expect(countWords('   \n\t  \r\n   '), equals(0));
    });

    test('Normal English text counts correctly', () {
      expect(countWords('Checkout page failed on button click.'), equals(6));
    });

    test('Hinglish text counts correctly', () {
      expect(countWords('Checkout page pe promo code apply nahi ho raha hai'), equals(10));
    });

    test('Devanagari Hindi text counts correctly', () {
      expect(countWords('लॉगिन स्क्रीन पर बग है'), equals(5));
    });

    test('Punctuation-only tokens are ignored', () {
      expect(countWords('hello ... world !!!'), equals(2));
      expect(countWords('--- error , ---\tbug'), equals(2));
    });

    test('Multiple spaces, newlines, and tabs format correctly without double counting', () {
      expect(countWords('line1\n\nline2 \t line3   line4'), equals(4));
    });

    test('Exactly at limit (1000 words) counts 1000', () {
      final String thousandWords = List.generate(1000, (i) => 'word$i').join(' ');
      expect(countWords(thousandWords), equals(AppConfig.maxDescriptionWords));
    });

    test('Over limit (1001 words) counts 1001', () {
      final String overLimitText = List.generate(1001, (i) => 'word$i').join(' ');
      expect(countWords(overLimitText), equals(1001));
      expect(countWords(overLimitText) > AppConfig.maxDescriptionWords, isTrue);
    });
  });
}
