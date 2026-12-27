import 'package:flutter/foundation.dart';
import 'package:sure_mobile/fork/account_recalculation.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/transfer_publisher.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';

Map<String, dynamic> transferSideJson(
  String id, {
  required int cents,
  String currency = 'EUR',
  String account = 'Checking',
}) =>
    {
      'id': id,
      'name': 'Booking $id',
      'date': '2026-12-01',
      'amount_cents': cents,
      'currency': currency,
      'account': {'id': account, 'name': account, 'account_type': 'depository'},
    };

Map<String, dynamic> transactionJson(String id, {String? transferId, String kind = 'standard'}) => {
      'id': id,
      'name': 'Booking $id',
      'date': '2026-12-01',
      'amount': '€100.00',
      'currency': 'EUR',
      'classification': 'expense',
      'kind': kind,
      'account': {'id': 'checking', 'name': 'Checking'},
      'transfer': transferId == null ? null : {'id': transferId, 'status': 'confirmed'},
    };

Map<String, dynamic> transferDetailsJson({
  String id = 'transfer',
  String? notes,
  bool takesCategory = false,
  Map<String, dynamic>? category,
  bool hasFee = false,
  bool hidesInflow = false,
  List<String> tagIds = const [],
  bool? isContribution,
  bool canUpdate = true,
  bool canUpdateTags = true,
  bool canRemove = true,
  bool canMarkAsRecurring = false,
}) =>
    {
      'id': id,
      'status': 'confirmed',
      'notes': notes,
      'outflow_transaction': transferSideJson('$id-out', cents: 10000),
      'inflow_transaction':
          hidesInflow ? null : transferSideJson('$id-in', cents: -10000, account: 'Savings'),
      'fee_transactions': [if (hasFee) transferSideJson('$id-fee', cents: 150)],
      'category_editable': takesCategory,
      'category': category,
      'tag_ids': tagIds,
      'investment_contribution_switchable': isContribution != null,
      'investment_contribution': isContribution ?? false,
      'can_update': canUpdate,
      'can_update_tags': canUpdateTags,
      'can_remove': canRemove,
      'can_mark_as_recurring': canMarkAsRecurring,
      'transactions': [
        transactionJson('$id-out', transferId: id, kind: 'funds_movement'),
        transactionJson('$id-in', transferId: id, kind: 'funds_movement'),
      ],
    };

class FakeAuthProvider extends ChangeNotifier implements AuthProvider {
  String? token = 'token';
  int tokenRequests = 0;

  @override
  bool isAuthenticated = true;

  @override
  User? user;

  @override
  Future<String?> getValidAccessToken() async {
    tokenRequests++;
    return token;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeConnectivity extends ChangeNotifier implements ConnectivityService {
  @override
  bool isOnline;

  FakeConnectivity({this.isOnline = true});

  @override
  bool get isOffline => !isOnline;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAccountsProvider extends ChangeNotifier implements AccountsProvider {
  @override
  List<Account> accounts;

  FakeAccountsProvider(this.accounts);

  @override
  bool get isLoading => false;
  @override
  bool get isInitializing => false;
  @override
  bool get hasLoadFailed => false;
  @override
  bool get needsReload => false;
  @override
  String? get errorMessage => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Account account(
  String id, {
  String currency = 'EUR',
  String type = 'depository',
  String classification = 'asset',
}) =>
    Account(
      id: id,
      name: 'Account $id',
      balance: '€0.00',
      currency: currency,
      accountType: type,
      classification: classification,
    );

/// Notes what a screen publishes, with the token it used.
class RecordingTransferPublisher implements TransferPublisher {
  final calls = <String>[];

  @override
  Future<void> publish({required String accessToken, required TransferDetails details}) async =>
      calls.add('$accessToken: published ${details.id}');

  @override
  Future<void> publishRemoval({
    required String accessToken,
    required String transferId,
    TransferRemoval? removal,
  }) async =>
      calls.add('$accessToken: removed $transferId${removal == null ? ' without an answer' : ''}');

  @override
  Future<void> publishReview({
    required String accessToken,
    Iterable<String> endedIds = const [],
  }) async =>
      calls.add('$accessToken: reviewed, ended ${endedIds.join(', ')}');

  @override
  Future<void> publishUnanswered({required String accessToken}) async =>
      calls.add('$accessToken: unanswered');
}

/// Notes which accounts are followed, and sends what it is given.
class RecordingRecalculations extends ChangeNotifier implements AccountRecalculations {
  final followed = <Set<String>>[];
  final recalculated = <Set<String>>[];

  /// Set when the server cannot be asked before a write.
  ForkApiException? unreachable;

  @override
  Future<T> write<T>({
    required String accessToken,
    required Set<String> accountIds,
    required Future<T> Function() request,
  }) async {
    final failure = unreachable;
    if (failure != null) throw failure;
    try {
      final answer = await request();
      followed.add(accountIds);
      return answer;
    } on ForkApiException catch (e) {
      if (!e.mayHaveSucceeded) rethrow;
      followed.add(accountIds);
      throw const UnconfirmedWriteException();
    }
  }

  @override
  Future<void> recalculate({
    required String accessToken,
    required Set<String> accountIds,
  }) async =>
      recalculated.add(accountIds);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
