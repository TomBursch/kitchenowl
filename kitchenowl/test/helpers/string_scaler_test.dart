import 'package:flutter_test/flutter_test.dart';
import 'package:fraction/fraction.dart';
import 'package:kitchenowl/helpers/string_scaler.dart';

void main() {
  group('StringScaler.scale', () {
    test('scales a mixed fraction as a single value', () {
      expect(StringScaler.scale('1 1/2 oz', Fraction(2)), '3 oz');
      expect(StringScaler.scale('1 1/2 oz', Fraction(1, 2)), '¾ oz');
    });

    test('scales a fraction glyph as a single value', () {
      expect(StringScaler.scale('½ egg', Fraction(5, 4)), '⅝ egg');
      expect(StringScaler.scale('½ egg', Fraction(2)), '1 egg');
    });

    test('scales a mixed fraction glyph as a single value', () {
      expect(StringScaler.scale('1½ oz', Fraction(2)), '3 oz');
      expect(StringScaler.scale('1 ½ oz', Fraction(2)), '3 oz');
    });

    test('still scales plain fractions and decimals', () {
      expect(StringScaler.scale('1/2 oz', Fraction(2)), '1 oz');
      expect(StringScaler.scale('1.5 oz', Fraction(2)), '3 oz');
      expect(StringScaler.scale('2 oz', Fraction(1, 2)), '1 oz');
    });
  });
}
