import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/feedback.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child, {Locale locale = const Locale('en')}) {
    return tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets('a retry shows that it runs and runs once', (tester) async {
    final answer = Completer<void>();
    var retries = 0;
    await pump(
      tester,
      PageMessage.failed(
        message: 'broken',
        onRetry: () {
          retries++;
          return answer.future;
        },
      ),
    );
    expect(find.byType(BusySpinner), findsNothing);

    await tester.tap(find.text('Try Again'));
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    expect(retries, 1);
    expect(spinnerIn<OutlinedButton>('Try Again'), findsOneWidget);
    expect(find.text('broken'), findsOneWidget);

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(BusySpinner), findsNothing);
    await tester.tap(find.text('Try Again'));
    expect(retries, 2);
  });

  testWidgets('an action that outlives its control does no harm', (tester) async {
    final answer = Completer<void>();
    await pump(tester, RetryButton(onRetry: () => answer.future));
    await tester.tap(find.text('Try Again'));
    await tester.pump();

    await pump(tester, const SizedBox());
    answer.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a deletion says when its extent is being counted or unknown', (tester) async {
    final count = Completer<int?>();
    Widget affected(Future<int?> count) => AffectedTransactions(
          key: ObjectKey(count),
          count: count,
          textOf: (count) => '$count affected',
          unknownText: 'unknown',
        );

    await pump(tester, affected(count.future));
    expect(find.byType(BusySpinner), findsOneWidget);
    count.complete(3);
    await tester.pumpAndSettle();
    expect(find.text('3 affected'), findsOneWidget);
    expect(find.byType(BusySpinner), findsNothing);

    await pump(tester, affected(Future.value()));
    await tester.pumpAndSettle();
    expect(find.text('unknown'), findsOneWidget);
  });
}
