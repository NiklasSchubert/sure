import '../api/fork_api_client.dart';
import '../merchant_rule.dart';
import 'feature_strings.dart';

class MerchantRuleStrings extends FeatureStrings {
  const MerchantRuleStrings(super.locale);
  MerchantRuleStrings.of(super.context) : super.of();

  String get title => text(en: 'Merge automatically', de: 'Automatisch zusammenführen');
  String get info => text(
        en: 'New transactions from your bank get the merchant whose rule matches. Merging '
            'merchants by hand adds a rule here. A merchant you chose yourself is never changed.',
        de: 'Neue Transaktionen deiner Bank bekommen den Händler, dessen Regel passt. Wenn du '
            'Händler von Hand zusammenführst, kommt hier eine Regel dazu. Ein Händler, den du '
            'selbst gewählt hast, wird nie geändert.',
      );
  String get empty => text(en: 'No rules yet', de: 'Noch keine Regeln');
  String get newRule => text(en: 'New rule', de: 'Neue Regel');
  String get editRule => text(en: 'Edit rule', de: 'Regel bearbeiten');
  String? origin(MerchantRuleOrigin origin) => switch (origin) {
        MerchantRuleOrigin.user => null,
        MerchantRuleOrigin.merge => text(en: 'From a merge', de: 'Durch Zusammenführen'),
        MerchantRuleOrigin.brand => text(en: 'Known brand', de: 'Bekannte Marke'),
      };
  String get recognizeBrands => text(
        en: 'Recognize known brands',
        de: 'Bekannte Marken erkennen',
      );
  String get recognizeBrandsHint => text(
        en: 'When your bank spells a well-known brand in several ways, all of them get the same '
            'merchant. When off, rules added by this no longer apply to new transactions.',
        de: 'Schreibt deine Bank eine bekannte Marke verschieden, bekommen alle Schreibweisen '
            'denselben Händler. Ausgeschaltet gelten die so entstandenen Regeln nicht mehr für '
            'neue Transaktionen.',
      );
  String get loadFailed => text(
        en: 'Could not load the rules',
        de: 'Die Regeln konnten nicht geladen werden',
      );

  String kind(MerchantRuleKind kind) => switch (kind) {
        MerchantRuleKind.exact => text(en: 'Name is', de: 'Name ist'),
        MerchantRuleKind.startsWith => text(en: 'Name starts with', de: 'Name beginnt mit'),
        MerchantRuleKind.contains => text(en: 'Name contains', de: 'Name enthält'),
      };
  String description(MerchantRule rule) =>
      '${kind(rule.kind)} ${text(en: '"${rule.name}"', de: '„${rule.name}“')}';

  String get kindLabel => text(en: 'When the', de: 'Wenn der');
  String get name => text(en: 'Text', de: 'Text');
  String get nameHint => text(
        en: 'Compares with the merchant your bank reports, or with the name of the transaction '
            'when there is none. Upper and lower case do not matter.',
        de: 'Verglichen wird mit dem Händler, den deine Bank meldet, oder ohne Händler mit dem '
            'Namen der Transaktion. Groß- und Kleinschreibung ist egal.',
      );
  String get nameMissing => text(en: 'Enter a text', de: 'Gib einen Text ein');
  String get nameTooShort => text(
        en: 'Enter at least 2 characters',
        de: 'Gib mindestens 2 Zeichen ein',
      );
  String get merchant => text(en: 'Use this merchant', de: 'Diesen Händler nehmen');
  String get merchantMissing => text(en: 'Choose a merchant', de: 'Wähl einen Händler');
  String get saved => text(en: 'Rule saved', de: 'Regel gespeichert');

  String get deleteQuestion => text(en: 'Delete rule?', de: 'Regel löschen?');
  String get deleteExplanation => text(
        en: 'New transactions are no longer matched by it. Transactions it already changed stay '
            'as they are.',
        de: 'Neue Transaktionen werden nicht mehr zugeordnet. Bereits geänderte Transaktionen '
            'bleiben, wie sie sind.',
      );
  String alsoUndo(int count) => text(
        en: count == 1
            ? 'Also change 1 transaction back to its previous merchant'
            : 'Also change $count transactions back to their previous merchants',
        de: count == 1
            ? 'Auch 1 Transaktion auf ihren vorherigen Händler zurücksetzen'
            : 'Auch $count Transaktionen auf ihre vorherigen Händler zurücksetzen',
      );
  String get deleted => text(en: 'Rule deleted', de: 'Regel gelöscht');

  String get existingTransactions => text(
        en: 'Existing transactions',
        de: 'Vorhandene Transaktionen',
      );
  String get nothingToChange => text(
        en: 'The rule changes no existing transaction',
        de: 'Die Regel ändert keine vorhandene Transaktion',
      );
  String matching(int count, String merchant) => text(
        en: count == 1
            ? '1 existing transaction would get the merchant $merchant.'
            : '$count existing transactions would get the merchant $merchant.',
        de: count == 1
            ? '1 vorhandene Transaktion würde den Händler $merchant bekommen.'
            : '$count vorhandene Transaktionen würden den Händler $merchant bekommen.',
      );
  String shownOf(int count) => text(
        en: 'Shows the latest $count.',
        de: 'Zu sehen sind die neuesten $count.',
      );
  String get noMerchant => text(en: 'No merchant', de: 'Kein Händler');
  String change(int count) => text(
        en: count == 1 ? 'Change 1 transaction' : 'Change $count transactions',
        de: count == 1 ? '1 Transaktion ändern' : '$count Transaktionen ändern',
      );
  String changed(int count) => text(
        en: count == 1 ? '1 transaction changed' : '$count transactions changed',
        de: count == 1 ? '1 Transaktion geändert' : '$count Transaktionen geändert',
      );
  String matched(int count) => text(
        en: count == 1
            ? '1 transaction has its merchant because of this rule.'
            : '$count transactions have their merchant because of this rule.',
        de: count == 1
            ? '1 Transaktion hat ihren Händler durch diese Regel.'
            : '$count Transaktionen haben ihren Händler durch diese Regel.',
      );
  String changeBack(int count) => text(
        en: count == 1 ? 'Change 1 transaction back' : 'Change $count transactions back',
        de: count == 1 ? '1 Transaktion zurücksetzen' : '$count Transaktionen zurücksetzen',
      );
  String get changeBackQuestion => text(en: 'Change back?', de: 'Zurücksetzen?');
  String get changeBackExplanation => text(
        en: 'These transactions get their previous merchants back. The rule stays for new '
            'transactions.',
        de: 'Diese Transaktionen bekommen ihre vorherigen Händler zurück. Für neue '
            'Transaktionen gilt die Regel weiter.',
      );
  String changedBack(int count) => text(
        en: count == 1 ? '1 transaction changed back' : '$count transactions changed back',
        de: count == 1 ? '1 Transaktion zurückgesetzt' : '$count Transaktionen zurückgesetzt',
      );

  String get matchedAutomatically => text(
        en: 'Matched automatically',
        de: 'Automatisch zugeordnet',
      );
  String reason(MerchantMatch match) {
    final name = match.name;
    final replaced = match.replacedMerchant;
    if (replaced == null) {
      return switch (match.kind) {
        MerchantRuleKind.exact => text(
            en: 'The transaction is named "$name".',
            de: 'Die Transaktion heißt „$name“.',
          ),
        MerchantRuleKind.startsWith => text(
            en: 'The name of the transaction starts with "$name".',
            de: 'Der Name der Transaktion beginnt mit „$name“.',
          ),
        MerchantRuleKind.contains => text(
            en: 'The name of the transaction contains "$name".',
            de: 'Der Name der Transaktion enthält „$name“.',
          ),
      };
    }
    final mergedInto = match.mergedInto;
    if (mergedInto != null) {
      return text(
        en: 'Replaces "$replaced", which was merged into "$mergedInto".',
        de: 'Ersetzt „$replaced“, das mit „$mergedInto“ zusammengeführt wurde.',
      );
    }
    if (match.isBrandSpelling) {
      return text(
        en: 'Replaces "$replaced", a known spelling of this brand.',
        de: 'Ersetzt „$replaced“, eine bekannte Schreibweise dieser Marke.',
      );
    }
    return switch (match.kind) {
      MerchantRuleKind.exact => text(en: 'Replaces "$replaced".', de: 'Ersetzt „$replaced“.'),
      MerchantRuleKind.startsWith => text(
          en: 'Replaces "$replaced", which starts with "$name".',
          de: 'Ersetzt „$replaced“, das mit „$name“ beginnt.',
        ),
      MerchantRuleKind.contains => text(
          en: 'Replaces "$replaced", which contains "$name".',
          de: 'Ersetzt „$replaced“, das „$name“ enthält.',
        ),
    };
  }

  String get undo => text(en: 'Undo', de: 'Rückgängig machen');
  String get undone => text(
        en: 'The transaction has its previous merchant again',
        de: 'Die Transaktion hat wieder ihren vorherigen Händler',
      );

  String get _noConnection => text(
        en: 'No connection to the server',
        de: 'Keine Verbindung zum Server',
      );
  String get _unsupported => text(
        en: 'The server cannot merge merchants automatically yet',
        de: 'Der Server kann Händler noch nicht automatisch zusammenführen',
      );
  String get _notFound => text(
        en: 'This no longer exists',
        de: 'Das gibt es nicht mehr',
      );
  String get _changeFailed => text(
        en: 'That did not work. Please try again.',
        de: 'Das hat nicht geklappt. Versuch es noch einmal.',
      );

  /// [fallback] stands in when the server only says that it failed.
  String failure(ForkApiException error, {String? fallback}) {
    if (error.isUnsentWrite) return neverSent;
    if (error.isUnauthorized) return signInAgain;
    if (error.isNetworkError) return _noConnection;
    if (error.errorCode == 'not_found') return _notFound;
    if (error.statusCode == 404) return _unsupported;

    final isRefusal = (error.statusCode ?? 0) >= 400 && (error.statusCode ?? 0) < 500;
    final message = isRefusal ? error.message : null;
    return message ?? fallback ?? _changeFailed;
  }
}
