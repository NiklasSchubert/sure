import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/account_manage_service.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/session.dart';

import '../../support/fake_sqflite.dart';
import 'account_entries_harness.dart';

const accountPath = '/api/v1/accounts/acc';

const allAbilities = {
  'edit': true,
  'delete': true,
  'unlink': false,
  'set_default': true,
  'reconcile': true,
};

Map<String, dynamic> accountDetails({
  String id = 'acc',
  String type = 'depository',
  Map<String, dynamic> typeDetails = const {},
  Map<String, dynamic> abilities = const {},
  Map<String, dynamic> changes = const {},
}) =>
    {
      'id': id,
      'name': 'Depot',
      'balance': '€1,000.00',
      'balance_decimal': '1000.0',
      'currency': 'EUR',
      'classification': 'asset',
      'account_type': type,
      'subtype': null,
      'status': 'active',
      'exclude_from_reports': false,
      'institution_name': 'Commerzbank',
      'institution_domain': null,
      'notes': null,
      'linked': false,
      'provider_name': null,
      'enable_category_matcher': null,
      'cost_basis_method': null,
      'is_default': false,
      'permission': 'owner',
      'logo': {'url': null, 'removable': false},
      'abilities': {...allAbilities, ...abilities},
      'type_details': typeDetails,
      'card_settings': null,
      ...changes,
    };

List<Map<String, String>> _choices(Map<String, String> labels) => [
      for (final MapEntry(key: value, value: label) in labels.entries)
        {'value': value, 'label': label},
    ];

Map<String, dynamic> _type(
  String type,
  String label, {
  bool isLiability = false,
  Map<String?, Map<String, String>> groups = const {},
}) =>
    {
      'account_type': type,
      'label': label,
      'classification': isLiability ? 'liability' : 'asset',
      'subtype_groups': [
        for (final MapEntry(key: group, value: subtypes) in groups.entries)
          {'label': group, 'subtypes': _choices(subtypes)},
      ],
    };

final Map<String, dynamic> formOptions = {
  'default_currency': 'EUR',
  'default_opening_balance_date': '2024-12-27',
  'earliest_date': '1996-12-28',
  'currencies': [
    {'code': 'EUR', 'name': 'Euro'},
    {'code': 'JPY', 'name': 'Japanese Yen'},
  ],
  'account_types': [
    _type('depository', 'Cash', groups: {
      null: {'checking': 'Checking', 'savings': 'Savings'},
    }),
    _type('investment', 'Investment', groups: {
      'Europe': {'pea': 'PEA'},
      'General': {'other': 'Other'},
    }),
    _type('crypto', 'Crypto', groups: {
      null: {'wallet': 'Crypto Wallet'},
    }),
    _type('property', 'Property', groups: {
      null: {'apartment': 'Apartment'},
    }),
    _type('vehicle', 'Vehicle'),
    _type('other_asset', 'Other Asset'),
    _type('credit_card', 'Credit Card', isLiability: true),
    _type('loan', 'Loan', isLiability: true, groups: {
      null: {'mortgage': 'Mortgage'},
    }),
    _type('other_liability', 'Other Liability', isLiability: true),
  ],
  'rate_types': _choices({'fixed': 'Fixed', 'variable': 'Variable'}),
  'day_count_conventions': _choices({'thirty_360': '30/360', 'actual_365': 'Actual/365'}),
  'insurance_rate_types': _choices({'level_term': 'Level term'}),
  'tax_treatments': _choices({'taxable': 'Taxable', 'tax_exempt': 'Tax-Exempt'}),
  'cost_basis_methods': _choices({'average': 'Average cost', 'fifo': 'First in, first out'}),
  'area_units': _choices({'sqft': 'Square feet', 'sqm': 'Square meters'}),
  'mileage_units': _choices({'mi': 'Miles', 'km': 'Kilometers'}),
  'max_term_months': 1200,
  'tags': [
    {'id': 'tag', 'name': 'House costs'},
  ],
};

/// A server that knows how to manage one account.
class AccountManageServer {
  /// What `GET details` and every write answer.
  Map<String, dynamic> details;

  /// Takes precedence over the usual answer when it completes with one.
  FutureOr<http.Response?> Function(http.Request request)? override;

  AccountManageServer([Map<String, dynamic>? details]) : details = details ?? accountDetails();

  late final server = AccountServer((request) async {
    final overridden = await override?.call(request);
    if (overridden != null) return overridden;
    if (request.url.path == '/api/v1/account_form') return jsonResponse(formOptions);
    if (request.method == 'DELETE' && request.url.path == accountPath) return http.Response('', 204);
    return jsonResponse(details, request.url.path == '/api/v1/accounts' ? 201 : 200);
  });

  late final service = AccountManageService(client: server.client);

  List<http.Request> get writes =>
      server.requests.where((request) => request.method != 'GET').toList();

  /// The account in the body of the only write.
  Map<String, dynamic> get sentAccount =>
      server.bodyOf(writes.single)['account'] as Map<String, dynamic>;

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(540, 1600),
    Locale texts = const Locale('en'),
  }) async {
    FakeSqflite.install();
    Session.reset();
    addTearDown(Session.reset);
    Session.current.keep<AccountRecalculations>(
      () => server.recalculations,
      owner: server.accounts,
    );
    await server.pump(tester, screen, size: size, texts: texts);
  }
}

http.Response refusal(int status, String error, [String? message]) =>
    jsonResponse({'error': error, 'message': message}, status);

/// Rails' answer of a server without the endpoints.
http.Response missingRoute() => jsonResponse({'status': 404, 'error': 'Not Found'}, 404);
