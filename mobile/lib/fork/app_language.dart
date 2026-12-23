import 'dart:ui';

import 'package:flutter/widgets.dart' show basicLocaleListResolution, visibleForTesting;

import '../l10n/app_localizations.dart';

/// The language the app shows on a phone set to [phoneLocales], resolved as
/// `MaterialApp` does it.
Locale appLocaleFor(List<Locale> phoneLocales) =>
    basicLocaleListResolution(phoneLocales, AppLocalizations.supportedLocales);

/// For code without a `BuildContext`. Also right in a background isolate, as
/// each engine gets the phone's languages.
Locale get appLocale =>
    debugAppLocale ?? appLocaleFor(PlatformDispatcher.instance.locales);

/// Replaces [appLocale] in tests, which run without a phone.
@visibleForTesting
Locale? debugAppLocale;
