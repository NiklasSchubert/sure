import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

/// The phone's regional format, for amounts and dates. The app's own locale
/// falls back to English for languages it has no translations for, so a German
/// phone would otherwise see "€1,234.50" instead of "1.234,50 €".
String get deviceLocale => Intl.verifiedLocale(
      WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag(),
      NumberFormat.localeExists,
      onFailure: (_) => 'en',
    )!;

/// A date of the server as the phone writes it, or as it is when unreadable.
String localizedDate(String isoDate) {
  final date = DateTime.tryParse(isoDate);
  return date == null ? isoDate : DateFormat.yMMMd(deviceLocale).format(date);
}

/// [DateTime.monday] to [DateTime.sunday].
int get firstWeekday => DateFormat(null, deviceLocale).dateSymbols.FIRSTDAYOFWEEK + 1;

/// Must complete before the first [DateFormat] in [deviceLocale]: intl only
/// ships English date names.
Future<void> loadDeviceDateFormats() => initializeDateFormatting(deviceLocale);
