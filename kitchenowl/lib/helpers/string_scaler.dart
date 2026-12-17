import 'package:fraction/fraction.dart';
import 'package:intl/intl.dart';
import 'dart:math' as math;

abstract class StringScaler {
  static String scale(String str, Fraction factor, [int decimals = 2]) {
    if (str.isEmpty) str = "1x";
    // Replace mixed fractions (e.g. "1 1/2") with a single decimal value,
    // otherwise the whole and fractional parts get scaled separately.
    str = str.replaceAllMapped(
      RegExp(r'(\d+)\s+(\d+)\/(\d+)'),
      (match) =>
          (int.parse(match.group(1)!) +
                  int.parse(match.group(2)!) / int.parse(match.group(3)!))
              .toString(),
    );
    // Same for mixed fraction glyphs (e.g. "1½" or "1 ½").
    str = str.replaceAllMapped(
      RegExp(r'(\d+)\s*(¼|½|¾|⅐|⅑|⅒|⅓|⅔|⅕|⅖|⅗|⅘|⅙|⅚|⅛|⅜|⅝|⅞)'),
      (match) {
        final glyphValue = switch (match.group(2)!) {
          '¼' => 0.25,
          '½' => 0.5,
          '¾' => 0.75,
          '⅐' => 1 / 7,
          '⅑' => 1 / 9,
          '⅒' => 0.1,
          '⅓' => 1 / 3,
          '⅔' => 2 / 3,
          '⅕' => 0.2,
          '⅖' => 0.4,
          '⅗' => 0.6,
          '⅘' => 0.8,
          '⅙' => 1 / 6,
          '⅚' => 5 / 6,
          '⅛' => 0.125,
          '⅜' => 0.375,
          '⅝' => 0.625,
          '⅞' => 0.875,
          _ => 0.0,
        };
        return (int.parse(match.group(1)!) + glyphValue).toString();
      },
    );
    // Replace custom unicode
    str = str.replaceAllMapped(RegExp('¼|½|¾|⅐|⅑|⅒|⅓|⅔|⅕|⅖|⅗|⅘|⅙|⅚|⅛|⅜|⅝|⅞'), (
      match,
    ) {
      switch (match.group(0)!) {
        case '¼':
          return '0.25';
        case '½':
          return '0.5';
        case '¾':
          return '0.75';
        case '⅐':
          return '0.142857142857';
        case '⅑':
          return '0.111111111111';
        case '⅒':
          return '0.1';
        case '⅓':
          return '0.333333333333';
        case '⅔':
          return '0.666666666667';
        case '⅕':
          return '0.2';
        case '⅖':
          return '0.4';
        case '⅗':
          return '0.6';
        case '⅘':
          return '0.8';
        case '⅙':
          return '0.166666666667';
        case '⅚':
          return '0.833333333333';
        case '⅛':
          return '0.125';
        case '⅜':
          return '0.375';
        case '⅝':
          return '0.625';
        case '⅞':
          return '0.875';
        default:
          return match.group(0)!;
      }
    });
    // replace , with .
    str = str.replaceAllMapped(
      RegExp(r',(\d)'),
      (match) => '.${match.group(1)}',
    );

    // replace 1/2 with .5
    str = str.replaceAllMapped(
      RegExp(r'(\d+((\.)\d+)?)\/(\d+((\.)\d+)?)'),
      (match) =>
          (double.tryParse(match.group(1)!)! /
                  double.tryParse(match.group(4)!)!)
              .toString(),
    );

    // find numbers and scale
    str = str.replaceAllMapped(RegExp(r'\d+((\.)\d+)?((e|E)\d+)?'), (match) {
      final scaledNumber =
          (double.tryParse(match.group(0)!)!.toFraction() * factor)
              .toMixedFraction();

      if (scaledNumber.fractionalPart.isFractionGlyph) {
        final prefix = scaledNumber.whole >= 1
            ? scaledNumber.whole.toString()
            : '';

        return '$prefix${scaledNumber.fractionalPart.toStringAsGlyph()}';
      }

      return NumberFormat.decimalPattern().format(
        (scaledNumber.toDouble() * math.pow(10, decimals)).round() /
            math.pow(10, decimals),
      );
    });

    return str;
  }
}
