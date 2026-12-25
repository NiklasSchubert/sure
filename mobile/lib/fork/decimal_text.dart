import 'package:intl/intl.dart';

import 'device_locale.dart';
import 'minor_units.dart';

/// Decimal numbers as text, "-1234.5" as the server writes them. Quantities and
/// prices have more digits than a double holds, so nothing here goes through one.

final _spacesAndApostrophes = RegExp("[\\s'’]");
final _minusSigns = RegExp('[\u2212\u2012\u2013\u2014]');

/// What the user typed in the phone's regional format, or null when it is not a
/// number. The other separator counts as a decimal one unless it groups
/// thousands: "0.125" stays an eighth on a German phone.
String? parseDecimalInput(String text) {
  final compact = text.replaceAll(_spacesAndApostrophes, '').replaceAll(_minusSigns, '-');
  final isNegative = compact.startsWith('-');
  final digits = isNegative ? compact.substring(1) : compact;

  final otherSeparator = _usesComma ? '.' : ',';
  final other = RegExp.escape(otherSeparator);
  final decimal = RegExp.escape(decimalSeparator);

  final isGrouped = RegExp('^[1-9]\\d{0,2}($other\\d{3})+($decimal\\d*)?\$').hasMatch(digits);
  final isPlain = RegExp('^(\\d+$decimal?\\d*|$decimal\\d+)\$').hasMatch(digits);
  final usesOtherAsDecimal = RegExp('^\\d*$other\\d+\$').hasMatch(digits);
  if (!isGrouped && !isPlain && !usesOtherAsDecimal) return null;

  final ungrouped = isGrouped ? digits.replaceAll(otherSeparator, '') : digits;
  final canonical = _normalize(ungrouped.replaceFirst(',', '.'));
  return isNegative && !isZeroDecimal(canonical) ? '-$canonical' : canonical;
}

bool isZeroDecimal(String decimal) => !decimal.contains(RegExp('[1-9]'));

bool isNegativeDecimal(String decimal) => decimal.startsWith('-') && !isZeroDecimal(decimal);

String absoluteDecimal(String decimal) => decimal.startsWith('-') ? decimal.substring(1) : decimal;

bool isSameDecimal(String one, String other) => normalizeDecimal(one) == normalizeDecimal(other);

/// Without zeros that say nothing: "10.0" becomes "10".
String normalizeDecimal(String decimal) {
  final digits = _normalize(absoluteDecimal(decimal));
  return isNegativeDecimal(decimal) ? '-$digits' : digits;
}

int decimalPlaces(String decimal) => _split(normalizeDecimal(decimal)).fraction.length;

int wholeDigits(String decimal) => _split(normalizeDecimal(absoluteDecimal(decimal))).whole.length;

/// [decimal] as the user would type it.
String decimalInput(String decimal) {
  final normalized = normalizeDecimal(decimal);
  return _usesComma ? normalized.replaceFirst('.', ',') : normalized;
}

String formatDecimal(String decimal, {int minDecimals = 0}) {
  final (:whole, :fraction) = _split(normalizeDecimal(absoluteDecimal(decimal)));
  final sign = isNegativeDecimal(decimal) ? '-' : '';
  final grouped = NumberFormat.decimalPattern(deviceLocale).format(int.parse(whole));
  final shownFraction = fraction.padRight(minDecimals, '0');
  if (shownFraction.isEmpty) return '$sign$grouped';
  return '$sign$grouped$decimalSeparator$shownFraction';
}

/// With the currency symbol where the phone's region puts it, and at least the
/// decimals the currency has, or [minDecimals].
String formatDecimalMoney(String decimal, String currency, {int? minDecimals}) {
  final amount = formatDecimal(
    absoluteDecimal(decimal),
    minDecimals: minDecimals ?? storedDecimalsOf(currency),
  );
  final sign = isNegativeDecimal(decimal) ? '-' : '';
  return '$sign${withCurrency(amount, currency)}';
}

/// [number] as it is, with the currency symbol beside it.
String withCurrency(String number, String currency) {
  const placeholder = 8;
  final frame = moneyFormat(currency, decimals: 0).format(placeholder);
  final shownPlaceholder = NumberFormat.decimalPattern(deviceLocale).format(placeholder);
  return frame.replaceFirst(shownPlaceholder, number);
}

/// A plain decimal while it is typed, which may still end in its point.
String formatTypedDecimal(String typed) {
  final [whole, ...fraction] = typed.split('.');
  return [formatDecimal(whole), ...fraction].join(decimalSeparator);
}

String get decimalSeparator => _usesComma ? ',' : '.';

/// The plain decimal of an amount as the server writes it in English, or null
/// when there is none. The separators in [text] depend on the currency, so only
/// its digits count.
String? decimalOfServerText(String text, String currency) {
  final digits = text.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;

  final decimals = decimalsForMinorUnits(minorUnitsOf(currency));
  final padded = digits.padLeft(decimals + 1, '0');
  final whole = padded.substring(0, padded.length - decimals);
  final fraction = padded.substring(padded.length - decimals);
  final sign = text.replaceAll(_minusSigns, '-').contains('-') ? '-' : '';
  return '$sign$whole.${fraction.isEmpty ? '0' : fraction}';
}

/// An amount as the server writes it in English, in the phone's format.
String inPhoneFormat(String text, String currency) {
  final decimal = decimalOfServerText(text, currency);
  final isUnreadable = decimal == null || currency.isEmpty;
  if (isUnreadable || deviceLocale.startsWith('en')) return text;
  return formatDecimalMoney(decimal, currency);
}

/// Null stays null, as [text] does without its [currency].
String? inPhoneFormatOrNull(String? text, String? currency) =>
    text == null || currency == null ? text : inPhoneFormat(text, currency);

bool get _usesComma => NumberFormat.decimalPattern(deviceLocale).symbols.DECIMAL_SEP == ',';

String _normalize(String unsigned) {
  final (:whole, :fraction) = _split(unsigned);
  final shortWhole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final shortFraction = fraction.replaceFirst(RegExp(r'0+$'), '');
  final shownWhole = shortWhole.isEmpty ? '0' : shortWhole;
  return shortFraction.isEmpty ? shownWhole : '$shownWhole.$shortFraction';
}

({String whole, String fraction}) _split(String decimal) {
  final [whole, ...rest] = decimal.split('.');
  return (whole: whole, fraction: rest.join());
}
