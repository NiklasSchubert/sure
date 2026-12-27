import '../api/fork_api_client.dart';
import 'feature_strings.dart';

class RuleStrings extends FeatureStrings {
  const RuleStrings(super.locale);
  RuleStrings.of(super.context) : super.of();

  String get title => text(en: 'Rules', de: 'Regeln');
  String get moreSubtitle => text(
        en: 'Categorize and change transactions automatically',
        de: 'Transaktionen automatisch kategorisieren und ändern',
      );

  // The list
  String get add => text(en: 'Add', de: 'Hinzufügen');
  String get newRule => text(en: 'New rule', de: 'Neue Regel');
  String get editRule => text(en: 'Edit rule', de: 'Regel bearbeiten');
  String get edit => text(en: 'Edit', de: 'Bearbeiten');
  String get newGroup => text(en: 'New group', de: 'Neue Gruppe');
  String get moreActions => text(en: 'More actions', de: 'Weitere Aktionen');
  String get empty => text(en: 'No rules yet', de: 'Noch keine Regeln');
  String get emptyHint => text(
        en: 'Rules change your transactions automatically with every sync.',
        de: 'Mit Regeln bearbeitest du Transaktionen automatisch bei jedem Konto-Sync.',
      );
  String get readOnlyHint => text(
        en: 'As a guest you can see the rules but not change them.',
        de: 'Als Gast kannst du die Regeln ansehen, aber nicht ändern.',
      );
  String get offline => text(
        en: 'Offline, showing the last loaded list',
        de: 'Offline, zuletzt geladene Liste',
      );
  String get offlineWithoutList => text(
        en: 'The rules are available once you are online',
        de: 'Die Regeln sind verfügbar, sobald du online bist',
      );
  String get searchRules => text(en: 'Search rules', de: 'Regeln suchen');
  String get noMatchingRules => text(en: 'No matching rules', de: 'Keine passenden Regeln');
  String get loadFailed => text(
        en: 'Could not load the rules',
        de: 'Die Regeln konnten nicht geladen werden',
      );
  String get unnamedRule => text(en: 'Unnamed rule', de: 'Unbenannte Regel');
  String switchLabel(String rule) => text(en: '"$rule" is on', de: '„$rule“ ist an');
  String get stops => text(en: 'Stops further rules', de: 'Stoppt weitere Regeln');
  String get immediate => text(en: 'Runs immediately', de: 'Läuft sofort');
  String deleteQuestion(String name) => text(en: 'Delete "$name"?', de: '„$name“ löschen?');
  String get deleteExplanation => text(
        en: 'What the rule already changed stays as it is.',
        de: 'Was die Regel schon geändert hat, bleibt so.',
      );
  String get deleteAll => text(en: 'Delete all rules', de: 'Alle Regeln löschen');
  String get deleteAllQuestion => text(en: 'Delete all rules?', de: 'Alle Regeln löschen?');
  String deleteAllExplanation(int count) => text(
        en: count == 1
            ? '1 rule and all groups are deleted for the whole family. This cannot be undone.'
            : '$count rules and all groups are deleted for the whole family. This cannot be undone.',
        de: count == 1
            ? '1 Regel und alle Gruppen werden für die ganze Familie gelöscht. Das lässt sich nicht rückgängig machen.'
            : '$count Regeln und alle Gruppen werden für die ganze Familie gelöscht. Das lässt sich nicht rückgängig machen.',
      );

  // The order
  String get changeOrder => text(en: 'Change order', de: 'Reihenfolge ändern');
  String get done => text(en: 'Done', de: 'Fertig');
  String get orderHint => text(
        en: 'Rules run from top to bottom. When a rule sets a field, rules further down leave '
            'that field alone. Drag rules and groups to change the order.',
        de: 'Regeln laufen von oben nach unten. Setzt eine Regel ein Feld, ändern weiter unten '
            'stehende Regeln dieses Feld nicht mehr. Ziehe Regeln und Gruppen, um die Reihenfolge '
            'zu ändern.',
      );
  String move(String name) => text(en: 'Move "$name"', de: '„$name“ verschieben');

  // Groups
  String groupSummary(int rules, int inactive) {
    final total = text(
      en: rules == 1 ? '1 rule' : '$rules rules',
      de: rules == 1 ? '1 Regel' : '$rules Regeln',
    );
    if (inactive == 0) return total;
    return '$total, ${text(en: '$inactive off', de: '$inactive aus')}';
  }

  String get emptyGroup => text(
        en: 'No rules in this group yet. Pick the group when you edit a rule.',
        de: 'Noch keine Regeln in dieser Gruppe. Wähle die Gruppe beim Bearbeiten einer Regel.',
      );
  String get groupName => text(en: 'Group name', de: 'Name der Gruppe');
  String get groupHint => text(
        en: 'Groups only tidy up the list. The rules still run from top to bottom.',
        de: 'Gruppen ordnen nur die Regelliste. Die Regeln laufen weiter von oben nach unten.',
      );
  String get nameMissing => text(en: 'Enter a name', de: 'Gib einen Namen ein');
  String get renameGroup => text(en: 'Rename', de: 'Umbenennen');
  String get switchGroupOn => text(en: 'Turn on all rules', de: 'Alle Regeln einschalten');
  String get switchGroupOff => text(en: 'Turn off all rules', de: 'Alle Regeln ausschalten');
  String notSwitched(int count) => text(
        en: count == 1
            ? '1 rule could not be switched. Open it to see why.'
            : '$count rules could not be switched. Open them to see why.',
        de: count == 1
            ? '1 Regel konnte nicht umgeschaltet werden. Öffne sie, um den Grund zu sehen.'
            : '$count Regeln konnten nicht umgeschaltet werden. Öffne sie, um den Grund zu sehen.',
      );
  String get deleteGroup => text(en: 'Delete group', de: 'Gruppe löschen');
  String get deleteGroupExplanation => text(
        en: 'The rules stay where they are, without a group. No rule is deleted.',
        de: 'Die Regeln bleiben an ihrer Stelle, nur ohne Gruppe. Keine Regel wird gelöscht.',
      );

  // The form
  String get ifTitle => text(en: 'If', de: 'Wenn');
  String get thenTitle => text(en: 'Then', de: 'Dann');
  String get allHaveToMatch => text(
        en: 'All of these have to match',
        de: 'Alle davon müssen zutreffen',
      );
  String get noConditions => text(
        en: 'Without a condition the rule changes every transaction',
        de: 'Ohne Bedingung ändert die Regel jede Transaktion',
      );
  String get noActions => text(en: 'Nothing happens yet', de: 'Noch passiert nichts');
  String get actionMissing => text(
        en: 'Add what the rule should do',
        de: 'Füge hinzu, was die Regel tun soll',
      );
  String get addCondition => text(en: 'Add condition', de: 'Bedingung hinzufügen');
  String get addConditionGroup => text(
        en: 'Add group of conditions',
        de: 'Bedingungsgruppe hinzufügen',
      );
  String get addAction => text(en: 'Add action', de: 'Aktion hinzufügen');
  String get remove => text(en: 'Remove', de: 'Entfernen');
  String removePart(String part) => text(en: 'Remove "$part"', de: '„$part“ entfernen');
  String get lockedPart => text(
        en: 'Cannot be changed in this version of the app. It stays as it is.',
        de: 'Lässt sich in dieser App-Version nicht ändern. Es bleibt, wie es ist.',
      );
  String get unavailableAction => text(
        en: 'Not available at the moment',
        de: 'Zurzeit nicht verfügbar',
      );
  String get details => text(en: 'Details', de: 'Details');
  String get ruleName => text(en: 'Rule name (optional)', de: 'Regelname (optional)');
  String get startingFrom => text(
        en: 'Only transactions from (optional)',
        de: 'Nur Transaktionen ab (optional)',
      );
  String get group => text(en: 'Group', de: 'Gruppe');
  String get noGroup => text(en: 'No group', de: 'Keine Gruppe');
  String get stopProcessing => text(
        en: 'Apply no further rules afterwards',
        de: 'Danach keine weiteren Regeln anwenden',
      );
  String get stopProcessingHint => text(
        en: 'Rules further down leave the transactions alone that this rule matches.',
        de: 'Weiter unten stehende Regeln ändern die Transaktionen nicht mehr, die diese Regel trifft.',
      );
  String get applyImmediately => text(
        en: 'Apply immediately to new and changed transactions',
        de: 'Sofort bei neuen und geänderten Transaktionen anwenden',
      );
  String get applyImmediatelyHint => text(
        en: 'Otherwise the rule runs with the next sync.',
        de: 'Sonst läuft die Regel beim nächsten Konto-Sync.',
      );
  String get showMatches => text(en: 'Show matching transactions', de: 'Passende Transaktionen zeigen');
  String get ruleChanged => text(
        en: 'The rule was changed meanwhile',
        de: 'Die Regel wurde inzwischen geändert',
      );
  String get loadCurrentExplanation => text(
        en: 'It was not saved, as that would undo the other change. You can load the current '
            'rule, which discards what you entered here.',
        de: 'Sie wurde nicht gespeichert, weil das die andere Änderung rückgängig machen würde. '
            'Du kannst die aktuelle Regel laden. Deine Eingaben hier gehen dabei verloren.',
      );
  String get loadCurrent => text(en: 'Load current rule', de: 'Aktuelle Regel laden');
  String get optionsFailed => text(
        en: 'Could not load the form',
        de: 'Das Formular konnte nicht geladen werden',
      );

  // The sheets for one part
  String get condition => text(en: 'Condition', de: 'Bedingung');
  String get action => text(en: 'Action', de: 'Aktion');
  String get field => text(en: 'What to look at', de: 'Worauf geachtet wird');
  String get comparison => text(en: 'Comparison', de: 'Vergleich');
  String get valueLabel => text(en: 'Value', de: 'Wert');
  String get choose => text(en: 'Choose', de: 'Auswählen');
  String get search => text(en: 'Search', de: 'Suchen');
  String get nothingFound => text(en: 'Nothing found', de: 'Nichts gefunden');
  String get valueMissing => text(en: 'Enter a value', de: 'Gib einen Wert ein');
  String get choiceMissing => text(en: 'Choose something', de: 'Wähle etwas aus');
  String get numberInvalid => text(en: 'Enter a number', de: 'Gib eine Zahl ein');
  String get detailHint => text(
        en: 'For example merchant_category_code=5411',
        de: 'Zum Beispiel merchant_category_code=5411',
      );
  String get hiddenChoice => text(
        en: 'something you cannot see',
        de: 'etwas, das du nicht sehen kannst',
      );

  // Splits
  String get split => text(en: 'Split', de: 'Split');
  String get addSplit => text(en: 'Add split', de: 'Split hinzufügen');
  String get splitHint => text(
        en: 'Fixed amounts come off first, percentages share the rest. A rule that splits has no '
            'other actions. With only fixed amounts it needs a condition on the exact amount.',
        de: 'Feste Beträge werden zuerst abgezogen, Prozente teilen sich den Rest. Eine Regel mit '
            'Aufteilung darf keine weiteren Aktionen haben. Nur mit festen Beträgen braucht sie '
            'eine Bedingung mit dem genauen Betrag.',
      );
  String splitsMissing(int count) => text(
        en: 'Add at least $count splits',
        de: 'Füge mindestens $count Splits hinzu',
      );
  String get splitTotalInvalid => text(
        en: 'The percentages have to add up to 100',
        de: 'Die Prozentwerte müssen zusammen 100 ergeben',
      );
  String get splitType => text(en: 'Type', de: 'Split-Typ');
  String get fixedAmount => text(en: 'Fixed amount', de: 'Fester Betrag');
  String get percentage => text(en: 'Percent', de: 'Prozent');
  String get splitName => text(en: 'Name of the split', de: 'Name des Splits');
  String get category => text(en: 'Category', de: 'Kategorie');
  String get merchant => text(en: 'Merchant', de: 'Händler');
  String get noMerchant => text(en: 'No merchant', de: 'Kein Händler');
  String get tags => text(en: 'Tags', de: 'Tags');
  String get noTags => text(en: 'No tags', de: 'Keine Tags');
  String splitCount(int count) => text(
        en: count == 1 ? '1 split' : '$count splits',
        de: count == 1 ? '1 Split' : '$count Splits',
      );

  // Runs
  String get run => text(en: 'Run now', de: 'Jetzt anwenden');
  String get runAll => text(en: 'Run all rules', de: 'Alle Regeln anwenden');
  String runQuestion(String name) => text(en: 'Run "$name"?', de: '„$name“ anwenden?');
  String get runAllQuestion => text(en: 'Run all rules?', de: 'Alle Regeln anwenden?');
  String get matches => text(en: 'Matching transactions', de: 'Passende Transaktionen');
  String matchCount(int count) => text(
        en: count == 1 ? '1 transaction matches.' : '$count transactions match.',
        de: count == 1 ? '1 Transaktion passt.' : '$count Transaktionen passen.',
      );
  String get matchCountUnknown => text(
        en: 'Checking the pattern takes too long, so the matches could not be counted.',
        de: 'Das Prüfen des Musters dauert zu lange, daher ließen sich die Treffer nicht zählen.',
      );
  String hiddenMatches(int count) => text(
        en: count == 1
            ? '1 of them is in an account you cannot see.'
            : '$count of them are in accounts you cannot see.',
        de: count == 1
            ? '1 davon liegt in einem Konto, das du nicht sehen kannst.'
            : '$count davon liegen in Konten, die du nicht sehen kannst.',
      );
  String get newestShown => text(en: 'The newest of them', de: 'Die neuesten davon');
  String get runExplanation => text(
        en: 'The rule also overwrites what was set by hand, and it is turned on.',
        de: 'Die Regel überschreibt auch, was von Hand gesetzt wurde, und wird eingeschaltet.',
      );
  String get runAllExplanation => text(
        en: 'This includes rules that are off, and overwrites what was set by hand.',
        de: 'Auch ausgeschaltete Regeln laufen, und von Hand Gesetztes wird überschrieben.',
      );
  String rulesAbove(int count) => text(
        en: count == 1
            ? 'The active rule above it runs first.'
            : 'The $count active rules above it run first.',
        de: count == 1
            ? 'Die aktive Regel darüber läuft vorher.'
            : 'Die $count aktiven Regeln darüber laufen vorher.',
      );
  String aiCost(String cost) => text(
        en: 'AI is used. Estimated cost: about \$$cost.',
        de: 'Dafür wird KI verwendet. Geschätzte Kosten: ca. $cost \$.',
      );
  String get aiCostUnknown => text(
        en: 'AI is used, which may cost money at its provider. There is no estimate.',
        de: 'Dafür wird KI verwendet, was beim Anbieter Kosten verursachen kann. Eine Schätzung '
            'gibt es nicht.',
      );
  String get newRuleIsOff => text(
        en: 'The rule is saved but off. Turn it on or run it from the list.',
        de: 'Die Regel ist gespeichert, aber aus. Schalte sie in der Liste ein oder wende sie an.',
      );
  String get stayedOff => text(
        en: 'The rule is still off. Checking which transactions it already matches took too long, '
            'and without that it would send an email about all of them. Simplify its conditions '
            'and turn it on again.',
        de: 'Die Regel ist weiterhin aus. Die Prüfung, welche Transaktionen sie bereits erfasst, '
            'hat zu lange gedauert, und ohne sie würde sie zu allen eine E-Mail senden. '
            'Vereinfache ihre Bedingungen und schalte sie dann erneut ein.',
      );
  String get runQueued => text(
        en: 'The run has started. Pull down to see the result.',
        de: 'Die Ausführung läuft. Zieh nach unten, um das Ergebnis zu sehen.',
      );
  String get recentRuns => text(en: 'Recent runs', de: 'Letzte Ausführungen');
  String get noRuns => text(en: 'No runs yet', de: 'Noch keine Ausführungen');
  String get runsFailed => text(
        en: 'Could not load the runs',
        de: 'Die Ausführungen konnten nicht geladen werden',
      );
  String lastRun(String when, String outcome) => text(
        en: 'Last run $when: $outcome',
        de: 'Zuletzt gelaufen $when: $outcome',
      );
  String get runPending => text(en: 'still running', de: 'läuft noch');
  String get runFailed => text(en: 'failed', de: 'fehlgeschlagen');
  String runModified(int modified) => text(en: '$modified changed', de: '$modified geändert');
  String runProcessed(int processed) => text(en: '$processed checked', de: '$processed verarbeitet');
  String? executionType(String type) => switch (type) {
        'manual' => text(en: 'Manual', de: 'Manuell'),
        'scheduled' => text(en: 'Scheduled', de: 'Geplant'),
        'immediate' => text(en: 'Immediate', de: 'Sofort'),
        _ => null,
      };

  String get clearAiCache => text(en: 'Reset AI cache', de: 'KI-Cache zurücksetzen');
  String get clearAiCacheQuestion => text(en: 'Reset the AI cache?', de: 'KI-Cache zurücksetzen?');
  String get clearAiCacheExplanation => text(
        en: 'AI rules can then process all transactions again. This may cost money at the AI '
            'provider.',
        de: 'Dadurch können KI-Regeln alle Transaktionen erneut verarbeiten. Das kann beim '
            'KI-Anbieter Kosten verursachen.',
      );
  String get reset => text(en: 'Reset', de: 'Zurücksetzen');
  String get aiCacheCleared => text(
        en: 'The AI cache is being cleared. This may take a moment.',
        de: 'Der KI-Cache wird geleert. Das kann einen Moment dauern.',
      );

  // The parts of a rule. Null for those this app does not know.
  String? conditionName(String type) => switch (type) {
        'transaction_name' => text(en: 'Name', de: 'Name'),
        'transaction_amount' => text(en: 'Amount', de: 'Betrag'),
        'transaction_type' => text(en: 'Type', de: 'Art'),
        'transaction_merchant' => text(en: 'Merchant', de: 'Händler'),
        'transaction_category' => text(en: 'Category', de: 'Kategorie'),
        'transaction_tag' => text(en: 'Tag', de: 'Tag'),
        'transaction_details' => text(en: 'Details from the bank', de: 'Details der Bank'),
        'transaction_additional_detail' => text(
            en: 'Single detail (key=value)',
            de: 'Einzelnes Detail (Schlüssel=Wert)',
          ),
        'transaction_notes' => text(en: 'Notes', de: 'Notizen'),
        'transaction_account' => text(en: 'Account', de: 'Konto'),
        _ => null,
      };

  String? operatorName(String operator) => switch (operator) {
        'like' => text(en: 'contains', de: 'enthält'),
        'not_like' => text(en: 'does not contain', de: 'enthält nicht'),
        'starts_with' => text(en: 'starts with', de: 'beginnt mit'),
        'ends_with' => text(en: 'ends with', de: 'endet mit'),
        'matches_regex' => text(en: 'matches regex', de: 'entspricht Regex'),
        '=' => text(en: 'is', de: 'ist'),
        '!=' => text(en: 'is not', de: 'ist nicht'),
        'is_null' => text(en: 'is empty', de: 'ist leer'),
        'is_not_null' => text(en: 'is not empty', de: 'ist nicht leer'),
        '>' => text(en: 'is greater than', de: 'ist größer als'),
        '>=' => text(en: 'is at least', de: 'ist mindestens'),
        '<' => text(en: 'is less than', de: 'ist kleiner als'),
        '<=' => text(en: 'is at most', de: 'ist höchstens'),
        _ => null,
      };

  String? transactionType(String? type) => switch (type) {
        'income' => text(en: 'Income', de: 'Einnahme'),
        'expense' => text(en: 'Expense', de: 'Ausgabe'),
        'transfer' => transfer,
        _ => null,
      };

  String? groupOperator(String operator) => switch (operator) {
        'and' => text(en: 'All of these', de: 'Alle davon'),
        'or' => text(en: 'At least one of these', de: 'Mindestens eine davon'),
        _ => null,
      };

  String moreParts(int count) => text(en: '+$count more', de: '+$count weitere');

  String? actionName(String type) => switch (type) {
        'set_transaction_category' => text(en: 'Set category', de: 'Kategorie setzen'),
        'set_transaction_tags' => text(en: 'Add tags', de: 'Tags hinzufügen'),
        'set_transaction_merchant' => text(en: 'Set merchant', de: 'Händler setzen'),
        'set_transaction_name' => text(en: 'Rename', de: 'Umbenennen'),
        'set_investment_activity_label' => text(
            en: 'Set investment activity',
            de: 'Anlageaktivität setzen',
          ),
        'exclude_transaction' => text(
            en: 'Exclude from budgets and reports',
            de: 'Aus Budgets und Berichten ausschließen',
          ),
        'set_as_transfer_or_payment' => text(
            en: 'Record as transfer or payment',
            de: 'Als Überweisung oder Zahlung erfassen',
          ),
        'split_transaction' => text(en: 'Split', de: 'Aufteilen'),
        'send_email_notification' => text(en: 'Send an email', de: 'E-Mail senden'),
        'fill_similar_merchants' => text(
            en: 'Fill missing merchants from similar transactions (no AI)',
            de: 'Fehlende Händler aus ähnlichen Transaktionen übernehmen (ohne KI)',
          ),
        'bayes_categorize' => text(
            en: 'Categorize with the classifier (no AI)',
            de: 'Mit dem Klassifikator kategorisieren (ohne KI)',
          ),
        'auto_categorize' => text(en: 'Categorize with AI', de: 'Mit KI kategorisieren'),
        'auto_detect_merchants' => text(
            en: 'Detect merchants with AI',
            de: 'Händler mit KI erkennen',
          ),
        _ => null,
      };

  String quoted(String value) => text(en: '"$value"', de: '„$value“');

  // Failures
  String get _unsupported => text(
        en: 'The server is too old to manage rules from the app. Update Sure on the server first.',
        de: 'Der Server ist zu alt, um Regeln über die App zu verwalten. Aktualisiere zuerst Sure '
            'auf dem Server.',
      );
  String get _gone => text(
        en: 'This no longer exists',
        de: 'Das gibt es nicht mehr',
      );
  String get _changedMeanwhile => text(
        en: 'The rules changed meanwhile. This is their current order.',
        de: 'Die Regeln haben sich inzwischen geändert. Das ist ihre aktuelle Reihenfolge.',
      );
  String get _noAnswer => text(
        en: 'No answer from the server. It may have worked: check the list before you try again.',
        de: 'Der Server hat nicht geantwortet. Vielleicht hat es geklappt: Schau in die Liste, '
            'bevor du es noch einmal versuchst.',
      );
  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _changeFailed => text(
        en: 'Could not change the rules',
        de: 'Die Regeln konnten nicht geändert werden',
      );

  String changeFailure(ForkApiException error) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isNetworkError) return _noAnswer;
    if (error.errorCode == 'layout_changed') return _changedMeanwhile;
    if (error.errorCode == 'rule_changed') return ruleChanged;
    return loadFailure(error, _changeFailed);
  }

  String loadFailure(ForkApiException error, String fallback) {
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;
    if (error.errorCode == 'record_not_found') return _gone;
    if (error.statusCode == 404) return _unsupported;
    final isServerFault = (error.statusCode ?? 0) >= 500;
    return isServerFault ? fallback : error.message ?? fallback;
  }
}
