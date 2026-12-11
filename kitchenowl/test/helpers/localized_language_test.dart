import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/helpers/localized_language.dart';

void main() {
  test("supportedCurrencies includes AED and other ISO currencies", () {
    final codes =
        LocalizedLanguage.supportedCurrencies().map((c) => c.code).toSet();
    expect(codes, contains("AED"));
    expect(codes, contains("USD"));
    expect(codes, contains("EUR"));
    expect(codes, contains("SAR"));
  });

  test("currencyOf resolves ISO 4217 currency codes", () {
    expect(LocalizedLanguage.currencyOf("AED")?.code, "AED");
    expect(LocalizedLanguage.currencyOf("USD")?.code, "USD");
    expect(LocalizedLanguage.currencyOf("EUR")?.code, "EUR");
  });

  test("currencyOf resolves legacy locale strings", () {
    expect(LocalizedLanguage.currencyOf("en_US")?.code, "USD");
    expect(LocalizedLanguage.currencyOf("de_DE")?.code, "EUR");
    expect(LocalizedLanguage.currencyOf(null), isNull);
    expect(LocalizedLanguage.currencyOf(""), isNull);
  });

  test("currencyFormat formats ISO currency codes with household locale", () {
    final format = LocalizedLanguage.currencyFormat(
      currency: "AED",
      locale: "en_US",
    );
    expect(format.currencyName, "AED");
    expect(format.format(12.5), contains("12.50"));

    final noDecimals = LocalizedLanguage.currencyFormat(
      currency: "AED",
      locale: "en_US",
      decimalDigits: 0,
    );
    expect(noDecimals.currencyName, "AED");
    expect(noDecimals.format(12.5), contains("13"));
  });

  test("currencyFormat remains backward-compatible with legacy locales", () {
    final format = LocalizedLanguage.currencyFormat(
      currency: "en_US",
      locale: "de_DE",
    );
    expect(format.currencyName, "USD");

    final fallback = LocalizedLanguage.currencyFormat(
      currency: null,
      locale: "de_DE",
    );
    expect(fallback.currencyName, "EUR");
  });
}
