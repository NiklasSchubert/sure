import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';

void main() {
  group('TransactionMeta', () {
    test('reads the API fields', () {
      final meta = TransactionMeta.fromApiJson({
        'kind': 'standard',
        'excluded': false,
        'split_parent': false,
        'pending': true,
      });

      expect(meta.kind, 'standard');
      expect(meta.pending, isTrue);
      expect(meta.countsTowardsTotals, isTrue);
    });

    test('leaves transfers, card payments, exclusions and split parents out of totals', () {
      expect(const TransactionMeta(kind: 'funds_movement').countsTowardsTotals, isFalse);
      expect(const TransactionMeta(kind: 'cc_payment').countsTowardsTotals, isFalse);
      expect(const TransactionMeta(excluded: true).countsTowardsTotals, isFalse);
      expect(const TransactionMeta(splitParent: true).countsTowardsTotals, isFalse);
    });

    test('counts one-off and loan payments as spending', () {
      expect(const TransactionMeta(kind: 'one_time').countsTowardsTotals, isTrue);
      expect(const TransactionMeta(kind: 'loan_payment').countsTowardsTotals, isTrue);
    });

    test('survives a round trip through storage', () {
      const meta = TransactionMeta(kind: 'cc_payment', excluded: true, pending: true);
      expect(TransactionMeta.fromStored(meta.toStored()), meta);
    });

    test('reads the other account of a matched transfer', () {
      final meta = TransactionMeta.fromApiJson({
        'kind': 'funds_movement',
        'transfer': {
          'id': 't1',
          'amount': '€50.00',
          'currency': 'EUR',
          'other_account': {'id': 'a2', 'name': 'Savings', 'account_type': 'depository'},
        },
      });

      expect(meta.isTransfer, isTrue);
      expect(meta.otherAccountName, 'Savings');
      expect(meta.transferId, 't1');
    });

    test('reads a pending auto-match and the transfer hint', () {
      final pending = TransactionMeta.fromApiJson({
        'kind': 'standard',
        'transfer': {'id': 't1', 'status': 'pending'},
        'transfer_hint': false,
      });
      final confirmed = TransactionMeta.fromApiJson({
        'kind': 'funds_movement',
        'transfer': {'id': 't1', 'status': 'confirmed'},
      });
      final hinted = TransactionMeta.fromApiJson({'kind': 'standard', 'transfer_hint': true});

      expect(pending.transferPending, isTrue);
      expect(pending.isConfirmedTransfer, isFalse);
      expect(confirmed.transferPending, isFalse);
      expect(confirmed.isConfirmedTransfer, isTrue);
      expect(hinted.transferHint, isTrue);
      expect(pending.transferHint, isFalse);
      expect(TransactionMeta.fromStored(pending.toStored()), pending);
      expect(TransactionMeta.fromStored(hinted.toStored()), hinted);
    });

    test('reads the duplicate hint and keeps it through storage', () {
      final hinted = TransactionMeta.fromApiJson({'pending': true, 'possible_duplicate': true});
      final plain = TransactionMeta.fromApiJson({'pending': true});

      expect(hinted.possibleDuplicate, isTrue);
      expect(plain.possibleDuplicate, isFalse);
      expect(hinted, isNot(plain));
      expect(TransactionMeta.fromStored(hinted.toStored()), hinted);
    });

    test('tells the bank\'s transactions from those created here', () {
      final fromBank = TransactionMeta.fromApiJson({'external_id': 'b1', 'source': 'plaid'});
      final fromApp = TransactionMeta.fromApiJson({'external_id': 'l1', 'source': 'sure_mobile'});
      final byHand = TransactionMeta.fromApiJson({'external_id': null, 'source': null});
      final beforeThisField = TransactionMeta.fromStored({'k': 'standard'});

      expect(fromBank.isLinked, isTrue);
      expect(fromApp.isLinked, isFalse);
      expect(byHand.isLinked, isFalse);
      expect(beforeThisField.isLinked, isNull);
      expect(TransactionMeta.fromStored(fromBank.toStored()), fromBank);
      expect(TransactionMeta.fromStored(byHand.toStored()), byHand);
    });

    test('has no other account without a transfer or without its account', () {
      final unmatched = TransactionMeta.fromApiJson({'kind': 'funds_movement', 'transfer': null});
      final accountless = TransactionMeta.fromApiJson({
        'kind': 'funds_movement',
        'transfer': {'id': 't1'},
      });

      expect(unmatched.otherAccountName, isNull);
      expect(accountless.otherAccountName, isNull);
    });

    test('treats only funds movements and card payments as transfers', () {
      expect(const TransactionMeta(kind: 'funds_movement').isTransfer, isTrue);
      expect(const TransactionMeta(kind: 'cc_payment').isTransfer, isTrue);
      expect(const TransactionMeta(kind: 'loan_payment').isTransfer, isFalse);
      expect(const TransactionMeta(kind: 'standard').isTransfer, isFalse);
    });

    test('keeps the transfer through storage', () {
      const meta = TransactionMeta(
        kind: 'funds_movement',
        otherAccountName: 'Savings',
        transferId: 't1',
      );
      expect(TransactionMeta.fromStored(meta.toStored()), meta);
    });

    test('reads metadata stored before transfers were paired', () {
      final meta = TransactionMeta.fromStored({'k': 'funds_movement', 'o': 'Savings'});

      expect(meta.otherAccountName, 'Savings');
      expect(meta.transferId, isNull);
    });

    test('unknown transactions count, so totals work before the first sync', () {
      expect(TransactionMetaStore.instance.get('never-seen').countsTowardsTotals, isTrue);
    });
  });

  testWidgets('bundles the transfer icon', (tester) async {
    final svg = await rootBundle.loadString('assets/icons/lucide/arrow-left-right.svg');
    expect(svg, contains('lucide-arrow-left-right'));
  });

  group('parseHexColor', () {
    test('parses Sure category colours', () {
      expect(parseHexColor('#e99537'), const Color(0xFFE99537));
    });

    test('rejects anything else', () {
      expect(parseHexColor(null), isNull);
      expect(parseHexColor('#fff'), isNull);
      expect(parseHexColor('#zzzzzz'), isNull);
    });
  });
}
