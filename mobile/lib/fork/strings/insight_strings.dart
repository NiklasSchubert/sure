import 'feature_strings.dart';

class InsightStrings extends FeatureStrings {
  const InsightStrings(super.locale);
  InsightStrings.of(super.context) : super.of();

  String get title => text(en: 'Insights', de: 'Insights');
  String get moreSubtitle => text(
        en: "What's happening across your finances",
        de: 'Was sich in deinen Finanzen tut',
      );
  String get viewAll => text(en: 'View all insights', de: 'Alle Insights ansehen');

  String get noInsights => text(en: 'No insights yet', de: 'Noch keine Insights');
  String get noInsightsDescription => text(
        en: "Insights appear here once there's enough activity in your accounts. They refresh automatically every night.",
        de: 'Insights erscheinen hier, sobald in deinen Konten genug passiert ist. Sie werden jede Nacht aktualisiert.',
      );

  String get acknowledge => text(en: 'Got it', de: 'Verstanden');
  String get acknowledgeHint => text(
        en: 'Hide this until the numbers change',
        de: 'Ausblenden, bis sich die Zahlen ändern',
      );
  String get acknowledged => text(
        en: 'Insight dismissed',
        de: 'Verstanden – ausgeblendet, bis sich das ändert',
      );
  String get restored => text(en: 'Insight is back', de: 'Insight ist wieder da');
  String get noLongerApplies => text(
        en: 'This insight no longer applies, so it did not come back',
        de: 'Dieser Insight trifft nicht mehr zu und kam deshalb nicht zurück',
      );
  String get restoredNotShown => text(
        en: 'Undone, but the list could not be reloaded',
        de: 'Rückgängig gemacht, aber die Liste konnte nicht neu geladen werden',
      );

  String get checkForNew => text(en: 'Check for new insights', de: 'Nach neuen Insights suchen');
  String get checking => text(en: 'Checking…', de: 'Wird geprüft …');
  String get checkQueued => text(
        en: "We're generating fresh insights. Check back in a minute.",
        de: 'Wir erzeugen gerade neue Insights. Schau in einer Minute noch einmal vorbei.',
      );
  String get updated => text(en: 'Insights are up to date', de: 'Insights sind aktuell');
  String get nothingNewYet => text(
        en: 'No changes so far. Pull down later to look again.',
        de: 'Bisher keine Änderungen. Zieh die Liste später nach unten, um noch einmal nachzusehen.',
      );

  String get offline => text(
        en: 'Offline, showing the last loaded insights',
        de: 'Offline, zuletzt geladene Insights',
      );
  String get offlineWithoutList => text(
        en: 'You are offline and no insights have been loaded yet',
        de: 'Du bist offline und es wurden noch keine Insights geladen',
      );
  String get outdated => text(
        en: 'This list may be outdated. Pull down to reload it before you change anything.',
        de: 'Diese Liste ist vielleicht veraltet. Zieh sie nach unten, um sie neu zu laden, bevor du etwas änderst.',
      );
  String get loadFailed => text(
        en: 'Could not load insights',
        de: 'Insights konnten nicht geladen werden',
      );
  String get actionFailed => text(
        en: 'That did not work, try again',
        de: 'Das hat nicht geklappt, versuche es noch einmal',
      );
  String get outcomeUnknown => text(
        en: 'No clear answer from the server. The change may have been made. Reload before you try again.',
        de: 'Keine eindeutige Antwort vom Server. Die Änderung wurde vielleicht gespeichert. Lade neu, bevor du es noch einmal versuchst.',
      );
  String get checkOutcomeUnknown => text(
        en: 'No clear answer from the server. The check may be running, so look again in a minute.',
        de: 'Keine eindeutige Antwort vom Server. Die Prüfung läuft vielleicht, schau in einer Minute noch einmal nach.',
      );
  String get changedElsewhere => text(
        en: 'The insight has changed in the meantime, the list was reloaded',
        de: 'Der Insight hat sich inzwischen geändert, die Liste wurde neu geladen',
      );
  String get notForGuests => text(
        en: 'Guests can only read insights',
        de: 'Gäste können Insights nur lesen',
      );

  String get previewFeaturesOff => text(
        en: 'Insights are a preview feature. Turn on preview features in the settings under Display and preferences.',
        de: 'Insights sind eine Vorschau. Schalte Vorschaufunktionen in den Einstellungen unter „Anzeige und Funktionen“ ein.',
      );
  String get unsupportedByServer => text(
        en: 'The server does not offer insights to the app yet. Update it to see them here.',
        de: 'Der Server stellt der App noch keine Insights bereit. Aktualisiere ihn, um sie hier zu sehen.',
      );
  String get actionUnsupported => text(
        en: 'The server does not support this yet. Update it first.',
        de: 'Der Server unterstützt das noch nicht. Aktualisiere ihn zuerst.',
      );

  /// Null for a [type] this app does not know yet.
  String? typeName(String type) => switch (type) {
        'spending_anomaly' => text(en: 'Spending', de: 'Ausgaben'),
        'cash_flow_warning' => text(en: 'Cash flow', de: 'Liquidität'),
        'net_worth_milestone' => text(en: 'Net worth', de: 'Nettovermögen'),
        'subscription_audit' => text(en: 'Subscriptions', de: 'Abos'),
        'savings_rate_change' => text(en: 'Savings rate', de: 'Sparquote'),
        'idle_cash' => text(en: 'Idle cash', de: 'Ungenutztes Guthaben'),
        'budget_at_risk' || 'budget_on_track' => text(en: 'Budget', de: 'Budget'),
        'maintained_goal_depleted' => text(en: 'Reserve', de: 'Rücklage'),
        'bill_not_covered' => text(en: 'Bills', de: 'Rechnungen'),
        'loan_payment_change' => text(en: 'Loan payment', de: 'Kreditrate'),
        'bank_fees' => text(en: 'Fees', de: 'Gebühren'),
        'fixed_commitments_ratio' => text(en: 'Fixed commitments', de: 'Fixkosten'),
        _ => null,
      };

  String viewCategory(String category) => text(
        en: 'View $category transactions',
        de: 'Transaktionen zu $category ansehen',
      );
  String get viewFees => text(en: 'View fees', de: 'Gebühren ansehen');
  String get viewMonths => text(
        en: "View those months' transactions",
        de: 'Transaktionen dieser Monate ansehen',
      );
  String get goToAccount => text(en: 'Go to account', de: 'Zum Konto');
  String get viewLoan => text(en: 'View loan', de: 'Kredit ansehen');
  String get viewBudget => text(en: 'View budget', de: 'Budget ansehen');
  String get reviewRecurring => text(
        en: 'Review recurring transactions',
        de: 'Wiederkehrende Buchungen prüfen',
      );
}
