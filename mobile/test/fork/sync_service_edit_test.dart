import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/transaction_cache_prune.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/services/offline_storage_service.dart';
import 'package:sure_mobile/services/sync_service.dart';

import '../support/fake_sqflite.dart';
import '../support/transaction_edit_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeSqflite.install();
  });

  http.Response page(Map<String, Object?> transaction) => jsonResponse({
        'transactions': [transaction],
        'pagination': {'page': 1, 'per_page': 100, 'total_count': 1, 'total_pages': 1},
      });

  Object? cachedDate() => FakeSqflite.instance.transactions.single['date'];

  test('an edit made while the pages are loading survives that sync, not the next one', () async {
    final edited = Transaction.fromJson(transactionJson(date: '2026-10-31'));
    final outdatedPage = page(transactionJson());

    await http.runWithClient(
      () => SyncService().syncFromServer(accessToken: 't'),
      () => MockClient((_) async {
        rememberEdit(edited);
        await OfflineStorageService().upsertTransactionFromServer(edited);
        return outdatedPage;
      }),
    );
    expect(cachedDate(), '2026-10-31');

    await http.runWithClient(
      () => SyncService().syncFromServer(accessToken: 't'),
      () => MockClient((_) async => page(transactionJson(date: '2026-10-20'))),
    );
    expect(cachedDate(), '2026-10-20');
  });
}
