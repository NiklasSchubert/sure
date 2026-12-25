import 'dart:math';

import 'package:intl/intl.dart';

import 'device_locale.dart';

const _defaultPerUnit = 100;

/// The server's minor units per major unit where they are not hundredths, from
/// config/currencies.yml. intl disagrees for some, like HUF, so its digits
/// cannot scale the server's `*_cents`.
const _perUnitByCurrency = {
  'BIF': 1, 'BYR': 1, 'CLP': 1, 'DJF': 1, 'GBX': 1, 'GNF': 1, 'HUF': 1, 'ISK': 1, //
  'JPY': 1, 'KMF': 1, 'KRW': 1, 'PYG': 1, 'RWF': 1, 'UGX': 1, 'VND': 1, 'VUV': 1, //
  'XAF': 1, 'XAG': 1, 'XAU': 1, 'XBA': 1, 'XBB': 1, 'XBC': 1, 'XBD': 1, 'XDR': 1, //
  'XOF': 1, 'XPD': 1, 'XPF': 1, 'XPT': 1, 'XTS': 1, //
  'MGA': 5, 'MRU': 5, //
  'BHD': 1000, 'IQD': 1000, 'JOD': 1000, 'KWD': 1000, 'LYD': 1000, 'OMR': 1000, 'TND': 1000, //
  'CLF': 10000, 'BTC': 100000000, 'DOGE': 100000000, 'ETH': 1000000000000000000,
};

const _maxShownDecimals = 8;

/// Amounts are decimal(19,4) on the server.
const _maxStoredDecimals = 4;
const maxStoredWholeDigits = 15;

int minorUnitsOf(String currency) => _perUnitByCurrency[currency] ?? _defaultPerUnit;

/// The fewest decimals that can write one minor unit: 2 for hundredths, 0 for
/// whole ones, and 1 for the fifths of the ariary.
int decimalsForMinorUnits(int perUnit) {
  var decimals = 0;
  while (decimals < _maxShownDecimals && pow(10, decimals) % perUnit != 0) {
    decimals++;
  }
  return decimals;
}

/// The decimals an amount in [currency] can have and the server can store.
int storedDecimalsOf(String currency) =>
    min(_maxStoredDecimals, decimalsForMinorUnits(minorUnitsOf(currency)));

/// Formats an amount in the server's minor units, its `*_cents`. [perUnit] is
/// for answers that say how many make one unit of [currency].
String formatMinorUnits(int cents, String currency, {int? perUnit}) {
  final unitsPerMajor = perUnit ?? minorUnitsOf(currency);
  return formatMajorUnits(
    cents / unitsPerMajor,
    currency,
    decimals: decimalsForMinorUnits(unitsPerMajor),
  );
}

/// For display only, as [amount] is no exact number.
String formatMajorUnits(double amount, String currency, {required int decimals}) =>
    moneyFormat(currency, decimals: decimals).format(amount);

/// intl's symbols that several currencies share, with the one that keeps it. A
/// currency of the phone's region that has the symbol comes first.
const _sharedSymbols = {
  r'$': null, '£': 'GBP', '¥': 'JPY', '₩': 'KRW', 'kr': null, 'Rs': null, //
  'Rial': null, 'Riyal': null, 'din': null, 'dh': null,
};

/// With a symbol no other currency has: "CA$" as on the web, or the code.
NumberFormat moneyFormat(String currency, {int? decimals}) {
  final simple = NumberFormat.simpleCurrency(
    locale: deviceLocale,
    name: currency,
    decimalDigits: decimals,
  );
  final symbol = simple.currencySymbol;
  if (!_sharedSymbols.containsKey(symbol)) return simple;

  final local = NumberFormat.simpleCurrency(locale: deviceLocale);
  final keeper = local.currencySymbol == symbol ? local.currencyName : _sharedSymbols[symbol];
  if (currency == keeper) return simple;

  final isBeforeAmount = simple.format(1).startsWith(symbol);
  final code = isBeforeAmount ? '$currency\u00a0' : currency;
  return NumberFormat.currency(
    locale: deviceLocale,
    name: currency,
    symbol: symbol == r'$' ? '${currency.substring(0, 2)}\$' : code,
    decimalDigits: simple.decimalDigits,
  );
}
