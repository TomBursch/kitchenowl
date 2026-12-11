import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:world_countries/world_countries.dart';

sealed class LocalizedLanguage {
  static final _isoCurrencyCode = RegExp(r'^[A-Z]{3}$');

  static FiatCurrency? _parseCurrencyCode(String? code) {
    if (code == null || !_isoCurrencyCode.hasMatch(code)) return null;
    return FiatCurrency.maybeFromAnyCode(code);
  }

  static String? nameOf(
    BuildContext context,
    String? code, [
    Map<String, String>? supportedLanguages,
  ]) {
    if (code == null || code.isEmpty) return null;
    final parsed = const LocalizationDelegate().parseLocale(code);
    if (parsed == null) return supportedLanguages?[code];

    final typedLocale = context.maybeLocale;
    final targetLocale = typedLocale ??
        Localizations.maybeLocaleOf(context).maybeToTypedLocale();
    final langName = typedLocale?.languageTranslations[parsed.language] ??
        parsed.language.maybeCommonNameFor(targetLocale);
    if (langName == null) return supportedLanguages?[code];

    if (parsed.countryCode != null) {
      final country = WorldCountry.maybeFromAnyCode(parsed.countryCode);
      final countryName = (country != null
              ? (typedLocale?.countryTranslations[country] ??
                  country.maybeCommonNameFor(targetLocale))
              : null) ??
          parsed.countryCode!;
      return '$langName ($countryName)';
    }

    if (parsed.script != null) {
      final scriptLabel = supportedLanguages?[code] ?? parsed.script!.name;
      return '$langName ($scriptLabel)';
    }

    return langName;
  }

  static FiatCurrency? currencyOf(String? currencyOrLocale) {
    if (currencyOrLocale == null || currencyOrLocale.isEmpty) return null;
    return _parseCurrencyCode(currencyOrLocale) ??
        FiatCurrency.maybeFromAnyCode(
          NumberFormat.simpleCurrency(locale: currencyOrLocale).currencyName,
        );
  }

  static String? currencyNameOf(
    BuildContext context,
    FiatCurrency? currency,
  ) {
    if (currency == null) return null;
    return context.maybeLocale?.currencyTranslations[currency] ?? currency.name;
  }

  static Iterable<FiatCurrency> supportedCurrencies([BuildContext? context]) {
    return context?.maybeLocale?.currencyTranslations.keys ?? FiatCurrency.list;
  }

  static NumberFormat currencyFormat({
    String? currency,
    String? locale,
    int? decimalDigits,
  }) {
    final effectiveLocale =
        (locale != null && locale.isNotEmpty) ? locale : null;
    final fiat = _parseCurrencyCode(currency);
    if (fiat != null) {
      return NumberFormat.simpleCurrency(
        locale: effectiveLocale,
        name: fiat.code,
        decimalDigits: decimalDigits,
      );
    }
    final legacyLocale =
        (currency != null && currency.isNotEmpty) ? currency : effectiveLocale;
    return NumberFormat.simpleCurrency(
      locale: legacyLocale,
      decimalDigits: decimalDigits,
    );
  }
}
