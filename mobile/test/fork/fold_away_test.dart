import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/fold_away.dart';

void main() {
  const contentHeight = 100.0;
  const midway = Duration(milliseconds: 100);
  final field = find.byType(TextField, skipOffstage: false);

  Future<void> pump(
    WidgetTester tester, {
    required bool isUnfolded,
    bool isFoldable = true,
    bool disablesAnimations = false,
  }) =>
      tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: disablesAnimations),
            child: Scaffold(
              body: Column(
                children: [
                  FoldAway(
                    isUnfolded: isUnfolded,
                    isFoldable: isFoldable,
                    child: const SizedBox(height: contentHeight, child: TextField()),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  double height(WidgetTester tester) => tester.getSize(find.byType(FoldAway)).height;

  testWidgets('grows and shrinks step by step, and keeps what was typed', (tester) async {
    await pump(tester, isUnfolded: false);
    expect(height(tester), 0);
    expect(find.byType(TextField), findsNothing);

    await pump(tester, isUnfolded: true);
    await tester.pump();
    await tester.pump(midway);
    expect(height(tester), inExclusiveRange(0, contentHeight));
    await tester.pumpAndSettle();
    expect(height(tester), contentHeight);
    await tester.enterText(field, 'kept');

    await pump(tester, isUnfolded: false);
    await tester.pump();
    await tester.pump(midway);
    expect(height(tester), inExclusiveRange(0, contentHeight));
    await tester.pumpAndSettle();
    expect(height(tester), 0);
    expect(find.text('kept', skipOffstage: false), findsOneWidget);
  });

  testWidgets('changes at once with reduced motion', (tester) async {
    await pump(tester, isUnfolded: false, disablesAnimations: true);
    await pump(tester, isUnfolded: true, disablesAnimations: true);
    await tester.pump();
    expect(height(tester), contentHeight);
    await pump(tester, isUnfolded: false, disablesAnimations: true);
    await tester.pump();
    expect(height(tester), 0);
  });

  testWidgets('changes at once when the content moves to another place', (tester) async {
    await pump(tester, isUnfolded: false);
    await pump(tester, isUnfolded: true, isFoldable: false);
    expect(height(tester), contentHeight);
    await pump(tester, isUnfolded: false);
    expect(height(tester), 0);
  });
}
