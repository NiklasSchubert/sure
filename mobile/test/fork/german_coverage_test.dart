import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/app_language.dart';
import 'package:sure_mobile/fork/strings/import_setup_strings.dart';
import 'package:sure_mobile/fork/strings/server_texts.dart';
import 'package:sure_mobile/fork/strings/upstream_texts.dart';

const _dartString = r"'(?:[^'\\]|\\.)*'" '|' r'"(?:[^"\\]|\\.)*"';

Map<String, String> _arbTexts(String language) {
  final arb = jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map;
  return {
    for (final MapEntry(:key, :value) in arb.entries)
      if (!'$key'.startsWith('@')) '$key': '$value',
  };
}

Set<String> _placeholders(String text) =>
    RegExp(r'\{(\w+)[,}]').allMatches(text).map((match) => match[1]!).toSet();

/// What [message] can read, one text for each branch of its plural.
List<String> _variants(String message) {
  final plural = RegExp(r'\{\w+, plural, ((?:\S+?\{(?:[^{}]|\{\w+\})*\}\s*)+)\}').firstMatch(message);
  if (plural == null) return [message];
  return [
    for (final branch in RegExp(r'\S+?\{((?:[^{}]|\{\w+\})*)\}').allMatches(plural[1]!))
      message.replaceRange(plural.start, plural.end, branch[1]!),
  ];
}

/// The generated code of each text, with placeholders as in the ARB file.
Map<String, String> _generatedTexts() {
  final code = File('lib/l10n/app_localizations_de.dart').readAsStringSync();
  return {
    for (final member in code.split('@override').skip(1))
      if (RegExp(r'String (?:get )?(\w+)').firstMatch(member) case final name?)
        name[1]!: member
            .replaceAllMapped(RegExp(r'\$\{?(\w+)\}?'), (match) => '{${match[1]}}')
            .replaceAll(r"\'", "'")
            .replaceAll(r'\n', '\n'),
  };
}

/// The texts upstream's providers and services put into an error.
Set<String> _errorTexts(String code) {
  final errors = RegExp(
    r"(?:\b_error(?:Message)?\s*=(?!=)|'error':|\berror:|\bfallback:|\bfailureMessage:|_responseErrorMessage\()"
    r'.*?(?:;|,\n)',
    dotAll: true,
  );
  final quoted = RegExp(r"'([A-Z](?:[^'\\\n]|\\.)*)'" '|' r'"([A-Z](?:[^"\\\n]|\\.)*)"');
  return {
    for (final error in errors.allMatches(code))
      for (final text in quoted.allMatches(error[0]!))
        (text[1] ?? text[2]!).replaceAllMapped(RegExp(r'\\(.)'), (match) => match[1]!),
  };
}

Map<String, String> _androidTexts(String folder) {
  final xml = File('android/app/src/main/res/$folder/strings_budget_widget.xml').readAsStringSync();
  final texts = <String, String>{};
  for (final string in RegExp(r'<string name="(\w+)">(.*?)</string>').allMatches(xml)) {
    texts[string[1]!] = string[2]!;
  }
  for (final plural in RegExp(r'<plurals name="(\w+)">(.*?)</plurals>', dotAll: true).allMatches(xml)) {
    for (final item in RegExp(r'quantity="(\w+)">(.*?)<').allMatches(plural[2]!)) {
      texts['${plural[1]}.${item[1]}'] = item[2]!;
    }
  }
  return texts;
}

Set<String> _formatArguments(String text) =>
    RegExp(r'%\d\$[sd]').allMatches(text).map((match) => match[0]!).toSet();

List<File> _dartFiles(String folder) => Directory(folder)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'))
    .toList();

void main() {
  group('app_de.arb', () {
    final english = _arbTexts('en');
    final german = _arbTexts('de');

    test('has every text of app_en.arb and no other', () {
      final missing = english.keys.toSet().difference(german.keys.toSet());
      final obsolete = german.keys.toSet().difference(english.keys.toSet());

      expect(missing, isEmpty, reason: 'Add these to app_de.arb, then run `flutter pub get`');
      expect(obsolete, isEmpty, reason: 'app_en.arb no longer has these');
    });

    test('has the same placeholders', () {
      for (final MapEntry(:key, :value) in english.entries) {
        for (final variant in _variants(german[key] ?? value)) {
          expect(_placeholders(variant), _placeholders(value), reason: '$key: $variant');
        }
      }
    });

    test('has every branch of a plural checked', () {
      expect(_variants('{n, plural, one{{n} Tag} other{Tage}} her'), ['{n} Tag her', 'Tage her']);
      expect(german.values.where((text) => text.contains(', plural,')), isNotEmpty);
      for (final message in german.values.where((text) => text.contains(', plural,'))) {
        expect(_variants(message), hasLength(2), reason: message);
      }
    });

    test('was generated', () {
      final generated = _generatedTexts();
      for (final MapEntry(:key, :value) in german.entries) {
        for (final variant in _variants(value)) {
          expect(generated[key], contains("'$variant'"), reason: 'Run `flutter pub get`');
        }
      }
    });
  });

  group('the language', () {
    for (final phone in [const Locale('de'), const Locale('de', 'AT'), const Locale('de', 'CH')]) {
      test('is German on a phone in $phone', () {
        expect(appLocaleFor([phone]), const Locale('de'));
      });
    }

    for (final phone in [const Locale('en', 'GB'), const Locale('fr', 'FR'), const Locale('pl')]) {
      test('is English on a phone in $phone', () {
        expect(appLocaleFor([phone]), const Locale('en'));
      });
    }

    test('is the first one of the phone that the app has', () {
      expect(appLocaleFor(const [Locale('fr', 'FR'), Locale('de', 'DE')]), const Locale('de'));
      expect(appLocaleFor(const [Locale('sv', 'SE'), Locale('de', 'DE')]), const Locale('sv'));
    });
  });

  test('the fork\'s texts differ between the languages unless the word is the same', () {
    const sameWords = {
      'Name', 'Text', 'Details', 'Split', 'Tag', 'Tags', 'Budget', 'Insights', //
      'Bank', 'In Sure', //
      'Import', 'Investment', 'Ticker', 'Website',
      'April', 'August', 'September', 'November',
      'Indigo', 'Orange', 'Pink',
      'plus', 'minus',
    };
    final pair = RegExp('en:\\s*($_dartString),\\s*de:\\s*($_dartString)');

    final untranslated = {
      for (final file in _dartFiles('lib/fork/strings'))
        for (final match in pair.allMatches(file.readAsStringSync()))
          if (match[1] == match[2]) match[1]!.substring(1, match[1]!.length - 1),
    };

    expect(untranslated.difference(sameWords), isEmpty);
  });

  group('upstream\'s hard-coded texts', () {
    test('that providers and services show have a translation', () {
      final untranslated = {
        for (final file in [..._dartFiles('lib/providers'), ..._dartFiles('lib/services')])
          for (final text in _errorTexts(file.readAsStringSync()))
            // Log tags
            if (!text.endsWith('Provider') && _isUntranslated(text)) '${file.path}: $text',
      };

      expect(untranslated, isEmpty, reason: 'Add these to upstream_texts.dart');
    });

    test('are found however the code writes them', () {
      for (final code in [
        "_error = 'Failed';",
        "_errorMessage =\n    result['error'] ?? 'Failed';",
        '''_error = "Failed";''',
        "return {'error':\n    'Failed',\n};",
        "return SyncResult(success: false, error: 'Failed');",
        "error: result['error'] as String? ?? 'Failed',\n",
        "'error': _responseErrorMessage(body, 'Failed'),\n",
      ]) {
        expect(_errorTexts(code), {'Failed'}, reason: code);
      }
      expect(_errorTexts('''_error = "Couldn't load";'''), {"Couldn't load"});
    });

    test('passed to translated() have a translation', () {
      final calls = RegExp("translated(?:To)?\\(\\s*(?:context|appLocale),\\s*'([^'\\\\]*)'");
      final untranslated = {
        for (final file in _dartFiles('lib'))
          for (final match in calls.allMatches(file.readAsStringSync()))
            if (!match[1]!.contains('{{') && _isUntranslated(match[1]!)) '${file.path}: ${match[1]}',
      };

      expect(untranslated, isEmpty, reason: 'Add these to upstream_texts.dart');
    });

    test('still exist when they have a translation', () {
      final sources = [
        for (final file in _dartFiles('lib'))
          if (!file.path.endsWith('upstream_texts.dart')) file.readAsStringSync(),
        for (final file in Directory('../app/controllers/api').listSync(recursive: true).whereType<File>())
          file.readAsStringSync(),
      ].join();

      // The body of the update dialog is put together from several literals
      final obsolete = upstreamTextsInGerman.keys.where(
        (text) => !text.contains('{{') && !text.split('#').every(sources.contains),
      );
      expect(obsolete, isEmpty, reason: 'Remove these from upstream_texts.dart');
    });

    test('keep numbers and leave out technical details', () {
      const german = Locale('de', 'DE');

      expect(
        translatedTo(german, 'Failed to delete 3 transactions'),
        '3 Transaktionen konnten nicht gelöscht werden',
      );
      expect(translatedTo(german, 'Login failed (status 502)'), 'Anmeldung fehlgeschlagen (Status 502)');
      expect(
        translatedTo(german, 'Network error: ClientException: reset'),
        'Netzwerkfehler. Prüf deine Internetverbindung und versuch es noch einmal.',
      );
      expect(translatedTo(const Locale('en'), 'Network error: reset'), networkErrorText);
      expect(
        translatedTo(german, 'unauthorized'),
        'Sitzung abgelaufen. Melde dich erneut an.',
      );
      expect(
        translatedTo(german, 'Failed to delete transaction: <html>'),
        'Transaktion konnte nicht gelöscht werden',
      );
      expect(translatedTo(german, 'Said by the server'), 'Said by the server');
      expect(translatedTo(const Locale('en'), 'Net Worth'), 'Net Worth');
      expect(translatedTo(null, 'Net Worth'), 'Net Worth');
    });
  });

  test('the server still has the English texts the app translates for it', () {
    final sources = [
      File('../app/models/import.rb').readAsStringSync(),
      File('../app/models/user.rb').readAsStringSync(),
      for (final folder in ['../app/controllers', '../app/models/transfer'])
        for (final file in Directory(folder).listSync(recursive: true).whereType<File>())
          file.readAsStringSync(),
      File('../config/locales/models/category/en.yml').readAsStringSync(),
    ].join();

    final obsolete = [...serverCategoriesInGerman.keys, ...serverMessagesInGerman.keys, wrongPictureType]
        .where((text) => !text.split('#').every(sources.contains));
    expect(obsolete, isEmpty, reason: 'Remove these from server_texts.dart');
  });

  test('server messages keep numbers, and unknown ones stay as they are', () {
    const german = Locale('de');

    expect(
      serverMessage(german, serverMessagesInGerman.keys.firstWhere((text) => text.contains('days apart')).replaceFirst('#', '30')),
      contains('höchstens 30 Tage'),
    );
    expect(
      serverMessage(german, 'You do not have permission to delete this transfer'),
      'Für diese Änderung fehlt dir die Berechtigung',
    );
    expect(
      serverMessage(german, 'Profilbild must be a JPEG or PNG'),
      'Wähl ein Bild im Format JPEG oder PNG',
    );
    expect(
      serverMessage(german, 'This is your address already'),
      'Das ist bereits deine Adresse',
    );
    expect(
      serverMessage(german, 'Unknown merchant id'),
      'Diesen Händler gibt es nicht mehr',
    );
    expect(serverMessage(german, 'Etwas anderes'), 'Etwas anderes');
    expect(serverMessage(const Locale('en'), 'Unknown tag id'), 'Unknown tag id');
  });

  test('every refusal of an import is worded in German', () {
    final sources = [
      '../app/models/transaction_import/auto_configuration.rb',
      '../app/models/import/setup.rb',
      '../app/models/import/setup/mapping_step.rb',
      '../app/controllers/concerns/api/v1/import_lookup.rb',
      '../app/controllers/concerns/api/v1/import_setup_steps.rb',
      '../app/controllers/api/v1/automatic_imports_controller.rb',
      '../app/controllers/api/v1/import_changes_controller.rb',
      '../app/controllers/api/v1/import_setups_controller.rb',
    ].map((path) => File(path).readAsStringSync()).join();
    final codes = RegExp(
      r'refuse\(:(\w+)|(?:refuse|render_refused|render_import_conflict|Refused\.new)\("(\w+)"|error: "(\w+)"',
    ).allMatches(sources).map((match) => match[1] ?? match[2] ?? match[3]!).toSet();
    expect(
      codes,
      containsAll(['date_format_unclear', 'already_importing', 'unknown_target', 'not_deletable']),
    );

    const strings = ImportSetupStrings(Locale('de'));
    // The app asks for the account then, and the size is a translated message
    const wordedElsewhere = {'account_required', 'file_too_large', 'not_found'};
    for (final code in codes.difference(wordedElsewhere)) {
      final error = ForkApiException(422, errorCode: code, message: 'English');
      expect(strings.refusal(error) ?? strings.failure(error), isNot('English'), reason: code);
    }
    expect(
      serverMessage(const Locale('de'), 'File is too large. Maximum size is 10MB.'),
      'Die Datei ist zu groß. Erlaubt sind höchstens 10 MB.',
    );
  });

  testWidgets('only names the server makes up are translated, not those of the user', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('de'),
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: Builder(builder: (inner) {
          context = inner;
          return const SizedBox();
        }),
      ),
    );
    await tester.pump();

    expect(serverCategoryName(context, 'Uncategorized'), 'Nicht kategorisiert');
    for (final own in ['Property', 'Loan', 'Transactions', 'Pending']) {
      expect(serverCategoryName(context, own), own);
    }
  });

  test('the home screen widgets have every text in German, with the same arguments', () {
    final english = _androidTexts('values');
    final german = _androidTexts('values-de');

    expect(english, isNotEmpty);
    expect(german.keys.toSet(), english.keys.toSet());
    for (final MapEntry(:key, :value) in english.entries) {
      expect(_formatArguments(german[key]!), _formatArguments(value), reason: key);
    }
  });
}

bool _isUntranslated(String english) {
  final example = english.replaceAll(RegExp(r'\$\w+|\$\{[^}]*\}'), '7');
  return translatedTo(const Locale('de'), example) == example &&
      !upstreamTextsInGerman.containsKey(example);
}
