import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:sure_mobile/providers/budgets_provider.dart';
import 'package:sure_mobile/services/budgets_service.dart';

import '../support/budget_fixtures.dart';

void main() {
  late int octoberCents;
  late int novemberCents;
  late bool isFailing;
  late bool isOffline;
  late BudgetsProvider provider;

  /// Holds back the answers for one budget, which keep the amounts of the time
  /// they were asked for.
  String? heldBudgetId;
  late Completer<void> release;

  setUp(() async {
    octoberCents = 1000;
    novemberCents = 2000;
    isFailing = false;
    isOffline = false;
    heldBudgetId = null;
    release = Completer();
    provider = BudgetsProvider(
      clock: () => DateTime(2026, 10, 19),
      isOffline: () => isOffline,
      service: BudgetsService(
        client: MockClient((request) async {
          final answer = await budgetsMockHandler(
            budgets: [
              budgetJson(budgetedCents: octoberCents),
              budgetJson(
                id: 'budget_nov',
                startDate: '2026-11-01',
                endDate: '2026-11-30',
                current: false,
                budgetedCents: novemberCents,
              ),
            ],
            categories: const [],
            statusCode: isFailing ? 500 : 200,
          )(request);
          final isHeld = heldBudgetId != null && request.url.path.endsWith('/budgets/$heldBudgetId');
          if (isHeld) await release.future;
          return answer;
        }),
      ),
    );
    addTearDown(() => provider.dispose());
    await provider.loadMonth(accessToken: 'token');
  });

  Future<void> load({bool forceRefresh = false}) =>
      provider.loadMonth(accessToken: 'token', forceRefresh: forceRefresh);

  test('a month that was loading during a change is loaded again', () async {
    heldBudgetId = 'budget_nov';
    provider.nextMonth();
    final outdatedLoad = load();
    await pumpEventQueue();
    provider.previousMonth();
    await load();

    heldBudgetId = null;
    novemberCents = 2500;
    provider.forgetOtherMonths();
    await load(forceRefresh: true);
    release.complete();
    await outdatedLoad;

    provider.nextMonth();
    await load();
    expect(provider.budget?.budgetedSpendingCents, 2500);
  });

  group('a changed month is loaded again on return', () {
    setUp(() {
      octoberCents = 1500;
      provider.forgetOtherMonths();
    });

    Future<void> leaveAndReturn() async {
      provider.nextMonth();
      await load();
      provider.previousMonth();
      await load();
    }

    test('when it was left before its reload began', () async {
      await leaveAndReturn();

      expect(provider.budget?.budgetedSpendingCents, 1500);
    });

    test('when its reload failed', () async {
      isFailing = true;
      await load(forceRefresh: true);
      expect(provider.refreshFailed, isTrue);
      expect(provider.budget?.budgetedSpendingCents, 1000);

      isFailing = false;
      await leaveAndReturn();

      expect(provider.budget?.budgetedSpendingCents, 1500);
    });

    test('when it was left while it reloaded', () async {
      heldBudgetId = 'budget_oct';
      final reload = load(forceRefresh: true);
      await pumpEventQueue();
      heldBudgetId = null;
      await leaveAndReturn();
      expect(provider.budget?.budgetedSpendingCents, 1500);

      release.complete();
      await reload;
      expect(provider.budget?.budgetedSpendingCents, 1500);
    });
  });

  test('a changed month is still shown offline', () async {
    provider.forgetOtherMonths();
    isOffline = true;

    await load();

    expect(provider.showingCachedWhileOffline, isTrue);
    expect(provider.budget?.budgetedSpendingCents, 1000);
  });
}
