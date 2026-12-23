import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/app_language.dart';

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
      'Name', 'Tags', 'Budget', 'Insights', //
      'April', 'August', 'September', 'November',
    };
    final pair = RegExp('en:\\s*($_dartString),\\s*de:\\s*($_dartString)');

    final untranslated = {
      for (final file in _dartFiles('lib/fork/strings'))
        for (final match in pair.allMatches(file.readAsStringSync()))
          if (match[1] == match[2]) match[1]!.substring(1, match[1]!.length - 1),
    };

    expect(untranslated.difference(sameWords), isEmpty);
  });
}
