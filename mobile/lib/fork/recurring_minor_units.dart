import 'package:intl/intl.dart';

import 'device_locale.dart';

typedef _MinorUnits = ({int perUnit, int decimals});

const _MinorUnits _hundredths = (perUnit: 100, decimals: 2);
const _MinorUnits _none = (perUnit: 1, decimals: 0);
const _MinorUnits _thousandths = (perUnit: 1000, decimals: 3);
const _MinorUnits _fifths = (perUnit: 5, decimals: 1);
const _MinorUnits _satoshis = (perUnit: 100000000, decimals: 8);

// intl disagrees with the server for currencies like HUF and RSD, so its
// digits cannot scale the server's `_cents`. Taken from config/currencies.yml.
const _byCurrency = <String, _MinorUnits>{
  'BIF': _none, 'BYR': _none, 'CLP': _none, 'DJF': _none, 'GBX': _none, //
  'GNF': _none, 'HUF': _none, 'ISK': _none, 'JPY': _none, 'KMF': _none, //
  'KRW': _none, 'PYG': _none, 'RWF': _none, 'UGX': _none, 'VND': _none, //
  'VUV': _none, 'XAF': _none, 'XAG': _none, 'XAU': _none, 'XBA': _none, //
  'XBB': _none, 'XBC': _none, 'XBD': _none, 'XDR': _none, 'XOF': _none, //
  'XPD': _none, 'XPF': _none, 'XPT': _none, 'XTS': _none, //
  'BHD': _thousandths, 'IQD': _thousandths, 'JOD': _thousandths, 'KWD': _thousandths, //
  'LYD': _thousandths, 'OMR': _thousandths, 'TND': _thousandths, //
  'MGA': _fifths, 'MRU': _fifths, //
  'CLF': (perUnit: 10000, decimals: 4), //
  'BTC': _satoshis, 'DOGE': _satoshis, //
  'ETH': (perUnit: 1000000000000000000, decimals: 8),
};

/// Formats an amount in the server's minor units, its `amount_cents`.
String formatMinorUnits(int cents, String currency) {
  final units = _byCurrency[currency] ?? _hundredths;
  return NumberFormat.simpleCurrency(
    locale: deviceLocale,
    name: currency,
    decimalDigits: units.decimals,
  ).format(cents / units.perUnit);
}
