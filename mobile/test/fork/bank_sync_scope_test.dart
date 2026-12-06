import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_scope.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/services/sync_service.dart';

class _BankSyncProbe extends StatelessWidget {
  const _BankSyncProbe();

  @override
  Widget build(BuildContext context) {
    final bankSync = context.watch<BankSyncController>();
    final surePull = context.watch<SurePullClock>();
    return Text('syncing: ${bankSync.isSyncing}, pulled: ${surePull.lastPulledAt}');
  }
}

void main() {
  late BankSyncController bankSync;
  late SurePullClock surePull;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    bankSync = BankSyncController(
      service: BankSyncService(),
      accessToken: () async => null,
      refreshData: () async {},
      isOnline: () => false,
    );
    surePull = SurePullClock(SyncService());
  });

  tearDown(() {
    bankSync.dispose();
    surePull.dispose();
  });

  testWidgets('a screen pushed from inside the scope still reaches its bank sync', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: bankSync),
            ChangeNotifierProvider.value(value: surePull),
          ],
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                BankSyncScope.route(context, (_) => const _BankSyncProbe()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('syncing: false, pulled: null'), findsOneWidget);
  });
}
