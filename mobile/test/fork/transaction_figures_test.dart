import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/models/transaction_split.dart';
import 'package:sure_mobile/providers/transaction_splits_provider.dart';

import '../support/transaction_edit_fixtures.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late TransactionSplitsProvider splits;

  setUp(() {
    binding.platformDispatcher.localeTestValue = const Locale('en', 'US');
    splits = TransactionSplitsProvider();
    recordMeta(manualOrigin);
  });
  tearDown(binding.platformDispatcher.clearLocaleTestValue);

  TransactionFigures figuresOf({
    String amount = '€12.50',
    String? amountDecimal = '12.5',
    String currency = 'EUR',
    String nature = 'expense',
    bool splitParent = false,
  }) {
    final figures = TransactionFigures(
      cachedTransaction(
        amount: amount,
        amountDecimal: amountDecimal,
        currency: currency,
        nature: nature,
        splitParent: splitParent,
      ),
      splits: splits,
    );
    addTearDown(figures.dispose);
    return figures;
  }

  group('what is locked', () {
    void expectLock(Map<String, Object?> meta, FigureLock lock, {bool date = true}) {
      recordMeta(meta);
      final figures = figuresOf()
        ..date = '2026-10-01'
        ..nature = 'income';
      figures.amountInput.text = '99';

      expect(figures.lock, lock);
      expect(figures.lock.locksDate, date);
      expect(figures.changes(), date ? isEmpty : {'date': '2026-10-01'});
    }

    test('nothing for a transaction entered by hand', () {
      expect(figuresOf().lock, FigureLock.none);
    });

    test('nothing for one created in this app, though it has an external id', () {
      recordMeta(appOrigin);
      expect(figuresOf().lock, FigureLock.none);
    });

    test('everything the bank reported, pending or not', () {
      expectLock(bankOrigin, FigureLock.fromBank);
      expectLock({...bankOrigin, 'pending': true}, FigureLock.fromBank);
    });

    test('everything as long as the origin is unknown', () {
      expectLock({}, FigureLock.unknownOrigin);
    });

    test('amount and type of a transfer, but not its date', () {
      expectLock(
        {
          ...manualOrigin,
          'kind': 'funds_movement',
          'transfer': {'id': 't1', 'status': 'confirmed'},
        },
        FigureLock.transfer,
        date: false,
      );
      expectLock({...manualOrigin, 'kind': 'loan_payment'}, FigureLock.transfer, date: false);
    });

    test('amount and type while an automatic match is open', () {
      expectLock(
        {
          ...manualOrigin,
          'kind': 'standard',
          'transfer': {'id': 't1', 'status': 'pending'},
        },
        FigureLock.unconfirmedTransfer,
        date: false,
      );
    });

    test('a split one, also when it was split on the open page', () {
      expect(figuresOf(splitParent: true).lock, FigureLock.split);

      final figures = figuresOf()..date = '2026-10-01';
      expect(figures.hasChanges, isTrue);
      splits.remember(
        TransactionSplit(
          transactionId: 'tx',
          amount: '€12.50',
          amountDecimal: '12.5',
          currency: 'EUR',
          children: const [],
        ),
      );

      expect(figures.lock, FigureLock.split);
      expect(figures.date, '2026-11-15');
      expect(figures.hasBlockedEntries, isTrue);
      expect(figures.hasChanges, isTrue);

      figures.discardBlockedEntries();
      expect(figures.hasChanges, isFalse);
    });
  });

  group('the amount', () {
    test('starts as the exact stored one in the format of the phone', () {
      binding.platformDispatcher.localeTestValue = const Locale('de', 'DE');

      expect(figuresOf(amountDecimal: '-1234.5').amountInput.text, '1234,50');
      expect(figuresOf(amountDecimal: '12.3456').amountInput.text, '12,3456');
      expect(figuresOf(amountDecimal: '1000.0', currency: 'JPY').amountInput.text, '1000');
    });

    test('is read without an exact one', () {
      // Created here and not synced since
      expect(figuresOf(amount: '1.234', amountDecimal: null).amountInput.text, '1.234');
      // From a server that sends no exact amount
      expect(figuresOf(amount: r'$1,234.50', amountDecimal: null).amountInput.text, '1234.50');
    });

    test('takes a comma as the decimal separator', () {
      for (final locale in [const Locale('de', 'DE'), const Locale('en', 'US')]) {
        binding.platformDispatcher.localeTestValue = locale;
        final figures = figuresOf();
        figures.amountInput.text = '13,75';

        expect(
          figures.changes(),
          {'amount': '13.75', 'nature': 'expense'},
        );
      }
    });

    test('is sent digit by digit, never through a floating point number', () {
      final figures = figuresOf();
      figures.amountInput.text = '123456789012345.67';

      expect(figures.changes()['amount'], '123456789012345.67');
    });

    for (final (currency, fitting, tooPrecise) in [
      ('EUR', '1.25', '1.255'),
      ('HUF', '1250', '1250.5'),
      ('JPY', '1250', '1250.5'),
      ('KWD', '1.255', '1.2555'),
    ]) {
      test('allows the decimals of $currency: $fitting, not $tooPrecise', () {
        final figures = figuresOf(currency: currency);

        figures.amountInput.text = fitting;
        expect(figures.amountProblem, isNull);

        figures.amountInput.text = tooPrecise;
        expect(figures.amountProblem, AmountProblem.tooPrecise);
      });
    }

    test('refuses what is no amount of 0 or more', () {
      final figures = figuresOf();
      for (final (text, problem) in [
        (' ', AmountProblem.missing),
        ('abc', AmountProblem.invalid),
        ('-5', AmountProblem.invalid),
        ('1234567890123456', AmountProblem.invalid),
        ('0', null),
      ]) {
        figures.amountInput.text = text;
        expect(figures.amountProblem, problem, reason: '"$text"');
        expect(figures.hasChanges, isTrue, reason: '"$text"');
      }
    });

    test('an old one with more decimals than usual can stay', () {
      final figures = figuresOf(amountDecimal: '12.3456')..date = '2026-11-16';

      expect(figures.amountProblem, isNull);
      expect(figures.changes(), {'date': '2026-11-16'});
    });

    test('written differently is no change', () {
      final figures = figuresOf();
      figures.amountInput.text = '12.500';

      expect(figures.hasChanges, isFalse);
    });
  });

  test('a new type alone leaves the amount to the server', () {
    final figures = figuresOf(amountDecimal: '12.3456')..nature = 'income';

    expect(figures.changes(), {'nature': 'income'});
  });

  test('a new amount of income stays income', () {
    final figures = figuresOf(amountDecimal: '-12.5', nature: 'income');
    figures.amountInput.text = '20';

    expect(figures.changes(), {'amount': '20', 'nature': 'income'});
  });

  test('what was sent before is sent again with the old value', () {
    final figures = figuresOf(amountDecimal: '12.3456');

    expect(
      figures.changes(resent: {'date', 'amount', 'nature'}),
      {'date': '2026-11-15', 'amount': '12.3456', 'nature': 'expense'},
    );
  });

  test('going back to the old values is no change', () {
    final figures = figuresOf()
      ..date = '2026-10-01'
      ..nature = 'income';
    expect(figures.hasChanges, isTrue);

    figures
      ..date = '2026-11-15'
      ..nature = 'expense';
    expect(figures.hasChanges, isFalse);
  });
}
