import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/bank_sync_scope.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/ink.dart';
import 'support/phone_harness.dart';

void main() {
  const firstColor = Color(0xFFFF0000);
  const secondColor = Color(0xFF0000FF);
  final secondPage = find.byKey(const Key('second'));

  Future<void> pumpApp(WidgetTester tester, {bool isStill = false}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SureTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: isStill),
          child: child!,
        ),
        home: Builder(
          builder: (context) => GestureDetector(
            onTap: () => Navigator.of(context).push(
              BankSyncScope.route<void>(
                context,
                (_) => const Scaffold(key: Key('second'), backgroundColor: secondColor),
              ),
            ),
            child: const ColoredBox(key: Key('first'), color: firstColor, child: SizedBox.expand()),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('first')));
    // Laid out unseen for one frame
    await tester.pump();
    await tester.pump();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
  }

  double topOf(WidgetTester tester) => tester.getTopLeft(secondPage).dy;

  testWidgets('a page fades in while it slides up, above a page that stays in place',
      (tester) async {
    await pumpApp(tester);
    await open(tester);
    expect(topOf(tester), phoneSize.height * 0.05);

    final tops = <double>[];
    final shares = <double>[];
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      final color = (await ScreenPixels.read(tester)).colorAt(phoneSize.center(Offset.zero));
      expect(color.a, 1);
      expect(color.g, 0, reason: 'Only the two pages can be seen');
      expect(color.r + color.b, moreOrLessEquals(1, epsilon: 0.01));
      expect(tester.getRect(find.byKey(const Key('first'), skipOffstage: false)),
          Offset.zero & phoneSize);
      tops.add(topOf(tester));
      shares.add(color.b);
    }
    expect(tops, [...tops]..sort((a, b) => b.compareTo(a)));
    expect(shares, [...shares]..sort());
    expect(shares.first, inExclusiveRange(0, 1));

    await tester.pump(const Duration(milliseconds: 50));
    expect(topOf(tester), 0);
    final arrived = await ScreenPixels.read(tester);
    expect(arrived.colorAt(phoneSize.center(Offset.zero)), secondColor);
  });

  testWidgets('back closes a page faster than it opened', (tester) async {
    await pumpApp(tester);
    await open(tester);
    await tester.pumpAndSettle();

    await goBack(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(secondPage, findsOneWidget);
    expect(topOf(tester), greaterThan(0));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump();
    expect(secondPage, findsNothing);
  });

  testWidgets('without animations a page is there at once', (tester) async {
    await pumpApp(tester, isStill: true);
    await open(tester);
    expect(topOf(tester), 0);
    final opened = await ScreenPixels.read(tester);
    expect(opened.colorAt(phoneSize.center(Offset.zero)), secondColor);

    await tester.pumpAndSettle();
    await goBack(tester);
    await tester.pumpAndSettle();
    expect(secondPage, findsNothing);
  });

  testWidgets('iOS keeps its own transition', (tester) async {
    await pumpApp(tester);
    await open(tester);
    expect(find.byType(CupertinoPageTransition), findsWidgets);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
