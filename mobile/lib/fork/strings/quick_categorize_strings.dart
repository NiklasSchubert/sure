import '../api/fork_api_client.dart';
import 'feature_strings.dart';

class QuickCategorizeStrings extends FeatureStrings {
  const QuickCategorizeStrings(super.locale);
  QuickCategorizeStrings.of(super.context) : super.of();

  String get title => text(en: 'Categorize transactions', de: 'Transaktionen kategorisieren');
  String remaining(int count) => text(
        en: count == 1
            ? '1 uncategorized transaction remaining'
            : '$count uncategorized transactions remaining',
        de: count == 1
            ? '1 Transaktion ohne Kategorie übrig'
            : '$count Transaktionen ohne Kategorie übrig',
      );

  String type({required bool isIncome}) =>
      isIncome ? text(en: 'Income', de: 'Einnahme') : text(en: 'Expense', de: 'Ausgabe');
  String transactionCount(int count) => text(
        en: count == 1 ? '1 transaction' : '$count transactions',
        de: count == 1 ? '1 Transaktion' : '$count Transaktionen',
      );
  String newestOnly(int count) => text(
        en: 'These are the newest $count. The others follow once these have a category.',
        de: 'Das sind die neuesten $count. Die übrigen folgen, sobald diese eine Kategorie haben.',
      );
  String selected(int count, int shown) => text(
        en: '$count of $shown selected',
        de: '$count von $shown ausgewählt',
      );
  String get selectAll => text(en: 'Select all', de: 'Alle auswählen');
  String get selectNone => text(en: 'Select none', de: 'Keine auswählen');

  String get createRule => text(
        en: 'Create categorization rule',
        de: 'Kategorisierungsregel erstellen',
      );
  String ruleExplanation(String ruleText, {required bool isIncome}) => text(
        en: 'With every account sync, ${isIncome ? 'income' : 'expenses'} whose name contains '
            '"$ruleText" will get this category, including transactions you already have. '
            'Categories you chose yourself stay.',
        de: 'Bei jeder Kontosynchronisierung bekommen ${isIncome ? 'Einnahmen' : 'Ausgaben'}, '
            'deren Name „$ruleText“ enthält, diese Kategorie, auch bereits vorhandene. '
            'Kategorien, die du selbst gewählt hast, bleiben.',
      );
  String ruleFindsNone(String ruleText) => text(
        en: 'None of these transactions has "$ruleText" in its name, so the rule would not find '
            'them. Change the text.',
        de: 'Keine dieser Transaktionen hat „$ruleText“ im Namen, die Regel würde sie also nicht '
            'finden. Ändere den Text.',
      );
  String get ruleRequested => text(
        en: 'You have already asked for this rule here.',
        de: 'Diese Regel hast du hier schon angefordert.',
      );
  String get changeRuleText => text(en: 'Change text', de: 'Text ändern');
  String get ruleTextLabel => text(en: 'Name contains', de: 'Name enthält');
  String get showMatches => text(en: 'Show matches', de: 'Treffer anzeigen');
  String noMatches(String ruleText) => text(
        en: 'No uncategorized transaction of this type contains "$ruleText"',
        de: 'Keine Transaktion dieser Art ohne Kategorie enthält „$ruleText“',
      );

  String get skip => text(en: 'Skip', de: 'Überspringen');
  String get chooseCategory => text(en: 'Choose category', de: 'Kategorie wählen');
  String get recentCategories => text(en: 'Recently used', de: 'Zuletzt verwendet');

  String categorized(int count, String category) => text(
        en: '${transactionCount(count)} categorized as $category',
        de: '${transactionCount(count)} kategorisiert als $category',
      );
  String ruleCreated(String name) => text(
        en: 'Rule "$name" created',
        de: 'Regel „$name“ erstellt',
      );
  String get ruleFailed => text(
        en: 'Transactions categorized, but the rule could not be created (it may already exist).',
        de: 'Transaktionen kategorisiert, aber die Regel ließ sich nicht anlegen (vielleicht gibt es sie schon).',
      );
  String leftAlone(int count) => text(
        en: count == 1
            ? '1 transaction was left out because it was changed in the meantime'
            : '$count transactions were left out because they were changed in the meantime',
        de: count == 1
            ? '1 Transaktion wurde ausgelassen, weil sie inzwischen geändert wurde'
            : '$count Transaktionen wurden ausgelassen, weil sie inzwischen geändert wurden',
      );
  String get undone => text(en: 'Categorization undone', de: 'Kategorisierung rückgängig gemacht');
  String get ruleKept => text(
        en: 'The rule was edited in the meantime, so it stays',
        de: 'Die Regel wurde inzwischen bearbeitet und bleibt deshalb bestehen',
      );
  String get ruleHadRun => text(
        en: 'The rule has already run. Other transactions it categorized keep the category',
        de: 'Die Regel ist schon gelaufen. Andere Transaktionen, die sie kategorisiert hat, behalten die Kategorie',
      );
  String get undoExpired => text(
        en: 'This can no longer be undone',
        de: 'Das lässt sich nicht mehr rückgängig machen',
      );

  String get allDone => text(
        en: 'All transactions are categorized',
        de: 'Alle Transaktionen sind kategorisiert',
      );
  String get allDoneDescription => text(
        en: 'Nothing left to do here.',
        de: 'Hier gibt es nichts mehr zu tun.',
      );
  String get endReached => text(en: "That's all for now", de: 'Das war’s fürs Erste');
  String get startOver => text(en: 'Show skipped ones again', de: 'Übersprungene noch einmal zeigen');

  String get offline => text(
        en: 'You are offline. Connect to the internet to categorize transactions.',
        de: 'Du bist offline. Stelle eine Verbindung her, um Transaktionen zu kategorisieren.',
      );
  String get loadFailed => text(
        en: 'Could not load the transactions',
        de: 'Die Transaktionen konnten nicht geladen werden',
      );
  String get saveFailed => text(
        en: 'Could not categorize the transactions',
        de: 'Die Transaktionen konnten nicht kategorisiert werden',
      );
  String get undoFailed => text(
        en: 'Could not undo the categorization',
        de: 'Die Kategorisierung konnte nicht rückgängig gemacht werden',
      );
  String get outcomeUnknown => text(
        en: 'The server did not answer, so it is unclear whether the change was saved. The list was loaded again.',
        de: 'Der Server hat nicht geantwortet, daher ist unklar, ob die Änderung gespeichert wurde. Die Liste wurde neu geladen.',
      );
  String get mayBeSaved => text(
        en: 'Your last change may have been saved',
        de: 'Deine letzte Änderung wurde möglicherweise gespeichert',
      );
  String get notForGuests => text(
        en: 'Guests cannot create rules',
        de: 'Gäste können keine Regeln anlegen',
      );
  String get unsupported => text(
        en: 'The server does not offer this to the app yet. Update it to categorize transactions here.',
        de: 'Der Server bietet das der App noch nicht an. Aktualisiere ihn, um hier Transaktionen zu kategorisieren.',
      );

  String failure(ForkApiException error, {required String fallback}) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return offline;
    if (error.statusCode == 404) return unsupported;
    if (error.errorCode == 'undo_expired') return undoExpired;
    if (error.errorCode == 'forbidden') return notForGuests;

    // The server words these in English, and no better than the fallback
    final isPlainFailure = const {'categorize_failed', 'undo_failed'}.contains(error.errorCode);
    final isServerFault = (error.statusCode ?? 0) >= 500;
    return isPlainFailure || isServerFault ? fallback : error.message ?? fallback;
  }
}
