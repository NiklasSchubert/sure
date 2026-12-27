import 'feature_strings.dart';

/// Bank connections, AI, the server's own settings and the links to the web app.
class AdministrationStrings extends FeatureStrings {
  const AdministrationStrings(super.locale);
  AdministrationStrings.of(super.context) : super.of();

  String get server => text(en: 'AI, server and web app', de: 'KI, Server und Web-App');
  String get serverSubtitle => text(
        en: 'Prompts, AI usage, self-hosting and pages in the browser',
        de: 'Prompts, KI-Nutzung, Self-Hosting und Seiten im Browser',
      );
  String get inApp => text(en: 'In this app', de: 'In dieser App');
  String get inBrowser => text(en: 'In the browser', de: 'Im Browser');
  String get opensBrowser => text(en: 'Opens the browser', de: 'Öffnet den Browser');

  String get connections => text(en: 'Bank connections', de: 'Bankverbindungen');
  String get connectionsSubtitle => text(
        en: 'State, sync now and how often',
        de: 'Zustand, jetzt synchronisieren und wie oft',
      );
  String get noConnections => text(en: 'No bank connections yet', de: 'Noch keine Bankverbindungen');
  String get manageConnections => text(
        en: 'Set up, renew or disconnect',
        de: 'Einrichten, erneuern oder trennen',
      );
  String get syncing => text(en: 'Syncing', de: 'Wird synchronisiert');
  String get needsAttention => text(
        en: 'Needs your attention in the browser',
        de: 'Braucht im Browser deine Aufmerksamkeit',
      );
  String get lastSyncFailed => text(
        en: 'The last sync failed',
        de: 'Die letzte Synchronisierung ist fehlgeschlagen',
      );
  String get neverSynced => text(en: 'Not synced yet', de: 'Noch nicht synchronisiert');
  String lastSynced(String time) => text(en: 'Synced $time', de: 'Synchronisiert $time');
  String get syncNow => text(en: 'Sync now', de: 'Jetzt synchronisieren');
  String get cancelSync => text(en: 'Cancel sync', de: 'Synchronisierung abbrechen');
  String get cancelling => text(
        en: 'The sync stops at its next step',
        de: 'Die Synchronisierung hält beim nächsten Schritt an',
      );
  String get frequency => text(en: 'Sync frequency', de: 'Synchronisierungsintervall');
  String get usualSyncOnly => text(
        en: 'Usual sync only',
        de: 'Nur übliche Synchronisierung',
      );
  String every(int minutes) {
    if (minutes < 60) return text(en: 'Every $minutes minutes', de: 'Alle $minutes Minuten');
    final hours = minutes ~/ 60;
    if (hours == 1) return text(en: 'Every hour', de: 'Jede Stunde');
    return text(en: 'Every $hours hours', de: 'Alle $hours Stunden');
  }

  String get prompts => text(en: 'AI prompts', de: 'KI-Prompts');
  String get promptsSubtitle => text(
        en: 'What the AI is told to do',
        de: 'Was der KI aufgetragen wird',
      );
  String get customPrompt => text(en: 'Your own text', de: 'Dein eigener Text');
  String get defaultPrompt => text(en: 'Default text', de: 'Standardtext');
  String get promptWarning => text(
        en: 'Your text replaces the default for the whole household, including its safety rules.',
        de: 'Dein Text ersetzt den Standard für den ganzen Haushalt, auch dessen Sicherheitsregeln.',
      );
  String get resetPrompt => text(en: 'Back to the default', de: 'Zurück zum Standard');
  String get resetPromptQuestion => text(
        en: 'Use the default text again?',
        de: 'Wieder den Standardtext verwenden?',
      );
  String get resetPromptExplanation => text(en: 'Your own text is lost.', de: 'Dein eigener Text geht verloren.');

  String get classifier => text(en: 'Classifier', de: 'Automatische Zuordnung');
  String get classifierSubtitle => text(
        en: 'Categories and merchants without AI',
        de: 'Kategorien und Händler ohne KI',
      );
  String get tuneClassifier => text(
        en: 'Tune the classifier',
        de: 'Automatische Zuordnung abstimmen',
      );
  String addRuleQuestion(String name) => text(
        en: 'Add the $name rule?',
        de: 'Regel „$name“ hinzufügen?',
      );
  String get addRuleExplanation => text(
        en: 'It was deleted, so there is nothing to switch on. It goes to the top of your rules.',
        de: 'Sie wurde gelöscht, deshalb lässt sich nichts einschalten. Sie kommt ganz nach oben '
            'in deine Regeln.',
      );
  String get addRule => text(en: 'Add rule', de: 'Regel hinzufügen');

  String get usage => text(en: 'AI usage', de: 'KI-Nutzung');
  String get usageSubtitle => text(en: 'Calls and their cost', de: 'Aufrufe und ihre Kosten');
  String get period => text(en: 'Period', de: 'Zeitraum');
  String lastDays(int days) => text(en: 'Last $days days', de: 'Letzte $days Tage');
  String get estimatedCost => text(en: 'Estimated cost', de: 'Geschätzte Kosten');
  String callCount(int count) => text(
        en: count == 1 ? '1 call' : '$count calls',
        de: count == 1 ? '1 Aufruf' : '$count Aufrufe',
      );
  String tokens(String count) => text(en: '$count tokens', de: '$count Token');
  String costKnownFor(int known, int all) => text(
        en: 'The price is known for $known of $all calls',
        de: 'Der Preis ist für $known von $all Aufrufen bekannt',
      );
  String pricesFrom(String date) => text(
        en: 'Standard prices as of $date, in US dollars. Your provider may charge other amounts.',
        de: 'Standardpreise vom $date in US-Dollar. Dein Anbieter kann andere Beträge berechnen.',
      );
  String get byTask => text(en: 'By task', de: 'Nach Aufgabe');
  String get byModel => text(en: 'By model', de: 'Nach Modell');
  String get latestCalls => text(en: 'Latest calls', de: 'Letzte Aufrufe');
  String get noUsage => text(en: 'No AI calls in this period', de: 'Keine KI-Aufrufe in diesem Zeitraum');
  String get failed => text(en: 'Failed', de: 'Fehlgeschlagen');
  String get unknownPrice => text(en: 'Price unknown', de: 'Preis unbekannt');

  String get selfHosting => text(en: 'Self-hosting', de: 'Self-Hosting');
  String get selfHostingSubtitle => text(
        en: 'AI provider, market data, sync and sign-up',
        de: 'KI-Anbieter, Marktdaten, Synchronisierung und Registrierung',
      );
  String get fixed => text(
        en: 'Fixed by an environment variable of the server',
        de: 'Durch eine Umgebungsvariable des Servers festgelegt',
      );
  String get isSet => text(en: 'Set', de: 'Hinterlegt');
  String get secretHint => text(
        en: 'The stored value stays hidden. Leave this empty to keep it.',
        de: 'Der hinterlegte Wert bleibt verborgen. Lass das Feld leer, um ihn zu behalten.',
      );
  String get remove => text(en: 'Remove', de: 'Entfernen');
  String removeQuestion(String label) => text(en: 'Remove "$label"?', de: '„$label“ entfernen?');
  String get removeExplanation => text(
        en: 'What needs it stops working until you enter a new one.',
        de: 'Was ihn braucht, funktioniert erst wieder, wenn du einen neuen eingibst.',
      );
  String byDefault(String shown) => text(en: 'Default: $shown', de: 'Standard: $shown');
  String get saved => text(en: 'Saved', de: 'Gespeichert');
  String get onlyInBrowser => text(
        en: 'This app cannot change this yet. Use the browser.',
        de: 'Diese App kann das noch nicht ändern. Nutz den Browser.',
      );

  String get inviteCodes => text(en: 'Invite codes', de: 'Einladungscodes');
  String get inviteCodesSubtitle => text(
        en: 'Each lets one person sign up',
        de: 'Mit jedem kann sich eine Person registrieren',
      );
  String get noInviteCodes => text(en: 'No unused codes', de: 'Keine unbenutzten Codes');
  String get newInviteCode => text(en: 'New code', de: 'Neuer Code');
  String get copy => text(en: 'Copy', de: 'Kopieren');
  String get copied => text(en: 'Copied', de: 'Kopiert');
  String get deleteInviteCodeQuestion => text(en: 'Delete this code?', de: 'Diesen Code löschen?');
  String get deleteInviteCodeExplanation => text(
        en: 'Nobody can sign up with it any more.',
        de: 'Damit kann sich niemand mehr registrieren.',
      );
}
