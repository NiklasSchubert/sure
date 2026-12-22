import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/strings/transaction_strings.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transaction_subtitle.dart';

void main() {
  const strings = TransactionStrings(Locale('en'));
  const matchedTransfer = TransactionMeta(
    kind: 'funds_movement',
    otherAccountName: 'Savings',
  );

  test('an outflow goes from this account to the other', () {
    final subtitle = transactionSubtitle(
      strings: strings,
      meta: matchedTransfer,
      isInflow: false,
      categoryName: 'Uncategorized',
      accountName: 'Checking',
    );

    expect(subtitle, 'Checking → Savings');
  });

  test('an inflow comes from the other account into this one', () {
    final subtitle = transactionSubtitle(
      strings: strings,
      meta: matchedTransfer,
      isInflow: true,
      categoryName: 'Uncategorized',
      accountName: 'Checking',
    );

    expect(subtitle, 'Savings → Checking');
  });

  test('an unmatched transfer says Transfer instead of a category', () {
    final subtitle = transactionSubtitle(
      strings: strings,
      meta: const TransactionMeta(kind: 'funds_movement'),
      isInflow: false,
      categoryName: 'Uncategorized',
      accountName: 'Checking',
    );

    expect(subtitle, 'Transfer · Checking');
  });

  test('a loan payment with a known other account shows the route', () {
    final subtitle = transactionSubtitle(
      strings: strings,
      meta: const TransactionMeta(kind: 'loan_payment', otherAccountName: 'Mortgage'),
      isInflow: false,
      categoryName: 'Housing',
      accountName: 'Checking',
    );

    expect(subtitle, 'Checking → Mortgage');
  });

  test('a normal expense is unchanged', () {
    final subtitle = transactionSubtitle(
      strings: strings,
      meta: const TransactionMeta(kind: 'standard'),
      isInflow: false,
      categoryName: 'Food',
      accountName: 'Checking',
    );

    expect(subtitle, 'Food · Checking');
  });
}
