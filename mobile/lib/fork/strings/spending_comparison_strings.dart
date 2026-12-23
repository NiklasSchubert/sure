import 'feature_strings.dart';

class SpendingComparisonStrings extends FeatureStrings {
  const SpendingComparisonStrings(super.locale);
  SpendingComparisonStrings.of(super.context) : super.of();

  String get title => text(en: 'Spending vs normal', de: 'Ausgaben im Vergleich zum Üblichen');
  String get moreSubtitle => text(
        en: 'Where you spend more or less than usual',
        de: 'Wo du mehr oder weniger ausgibst als üblich',
      );

  String get monthly => text(en: 'Monthly', de: 'Monatlich');
  String get quarterly => text(en: 'Quarterly', de: 'Vierteljährlich');
  String get yearly => text(en: 'Yearly', de: 'Jahr');
  String get last6Months => text(en: 'Last 6 Months', de: 'Letzte 6 Monate');
  String get last12Months => text(en: 'Last 12 Months', de: 'Letzte 12 Monate');
  String quarter(int quarter, int year) => 'Q$quarter $year';
  String yearToDate(int year) => text(en: 'YTD $year', de: '$year bis heute');
  String get previousPeriod => text(en: 'Previous period', de: 'Vorheriger Zeitraum');
  String get nextPeriod => text(en: 'Next period', de: 'Nächster Zeitraum');

  String summary({
    required String total,
    required String normal,
    required String baselineStart,
    required String baselineEnd,
  }) =>
      text(
        en: '$total spent in this period. Normal for a period this long is $normal, based on $baselineStart to $baselineEnd.',
        de: '$total in diesem Zeitraum ausgegeben. Üblich für einen so langen Zeitraum sind $normal, gemessen an $baselineStart bis $baselineEnd.',
      );
  String summarySoFar({
    required String total,
    required String normal,
    required String baselineStart,
    required String baselineEnd,
  }) =>
      text(
        en: '$total spent so far. Normal for this many days is $normal, based on $baselineStart to $baselineEnd.',
        de: '$total bisher ausgegeben. Üblich für so viele Tage sind $normal, gemessen an $baselineStart bis $baselineEnd.',
      );
  String summaryWithoutHistory(String total) => text(
        en: "$total spent in this period. There isn't enough earlier history yet to say what's normal.",
        de: '$total in diesem Zeitraum ausgegeben. Für einen Vergleich mit dem Üblichen reicht der bisherige Verlauf noch nicht.',
      );

  String get noSpending => text(
        en: 'No spending in this period.',
        de: 'Keine Ausgaben in diesem Zeitraum.',
      );
  String get whatChanged => text(en: 'What changed', de: 'Was sich geändert hat');
  String get noChanges => text(
        en: 'Spending matched normal in every category.',
        de: 'In jeder Kategorie lagen die Ausgaben im üblichen Rahmen.',
      );
  String get noHistory => text(
        en: 'Not enough earlier history to compare against yet.',
        de: 'Für einen Vergleich reicht der bisherige Verlauf noch nicht.',
      );
  String get whereItWent => text(en: 'Where it went', de: 'Wohin das Geld ging');
  String withoutSubcategory(String category) => text(
        en: '$category (no subcategory)',
        de: '$category (ohne Unterkategorie)',
      );

  String normal(String amount) => text(en: 'Normal: $amount', de: 'Üblich: $amount');
  String more(String amount) => text(
        en: '$amount more than normal',
        de: '$amount mehr als üblich',
      );
  String less(String amount) => text(
        en: '$amount less than normal',
        de: '$amount weniger als üblich',
      );

  String get showSubcategories => text(en: 'Show subcategories', de: 'Unterkategorien anzeigen');
  String get hideSubcategories => text(en: 'Hide subcategories', de: 'Unterkategorien ausblenden');

  String get offline => text(
        en: 'You are offline. The comparison is worked out on the server.',
        de: 'Du bist offline. Der Vergleich wird auf dem Server berechnet.',
      );
  String get outdated => text(
        en: 'Could not reload, these numbers may be outdated',
        de: 'Neu laden hat nicht geklappt, diese Zahlen sind vielleicht veraltet',
      );
  String get loadFailed => text(
        en: 'Could not load the comparison',
        de: 'Der Vergleich konnte nicht geladen werden',
      );
  String get unsupportedByServer => text(
        en: 'The server does not offer this comparison yet. Update it to see it here.',
        de: 'Der Server bietet diesen Vergleich noch nicht an. Aktualisiere ihn, um ihn hier zu sehen.',
      );
}
