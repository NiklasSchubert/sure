import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_card.dart';

import '../support/ink.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester, List<Widget> slivers, {ThemeData? theme}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme ?? SureTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: CustomScrollView(slivers: slivers)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget row(String title) => ListTile(title: Text(title), onTap: () {});

  Rect rowRect(WidgetTester tester, String title) =>
      tester.getRect(find.widgetWithText(ListTile, title));

  for (final (name, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    testWidgets('a single row shows ink in the shape of its group in $name mode', (tester) async {
      await pump(tester, [RowSection(title: 'Group', rows: [row('Only')])], theme: theme);

      final only = rowRect(tester, 'Only');
      expect(only.left, 16);
      expect(only.right, phoneSize.width - 16);
      expect(only.height, greaterThanOrEqualTo(48));
      await expectInk(tester, position: only.center, shape: only);
    });
  }

  testWidgets('only the corners of the group cut the ink of its rows', (tester) async {
    await pump(tester, [
      RowSection(rows: [row('First'), row('Second'), row('Last')]),
    ]);

    final second = rowRect(tester, 'Second');
    await expectInk(tester, position: second.center, shape: second, isRounded: false);

    for (final (title, rounded, square) in [
      ('First', Alignment.topLeft, Alignment.bottomLeft),
      ('Last', Alignment.bottomRight, Alignment.topRight),
    ]) {
      final inner = rowRect(tester, title).deflate(2);
      final resting = await ScreenPixels.read(tester);
      final gesture = await tester.startGesture(inner.center);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 300));
      final pressed = await ScreenPixels.read(tester);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(pressed.differsAt(resting, rounded.withinRect(inner)), isFalse, reason: title);
      expect(pressed.differsAt(resting, square.withinRect(inner)), isTrue, reason: title);
    }
  });

  testWidgets('a notice keeps clear of the header and loads again', (tester) async {
    var retries = 0;
    await pump(tester, [
      SliverToBoxAdapter(
        child: PageNotice(
          icon: Icons.cloud_off,
          text: 'Offline',
          onRetry: () async => retries++,
        ),
      ),
    ]);

    final fill = tester.getRect(
      find.descendant(of: find.byType(SureCard), matching: find.byType(DecoratedBox)),
    );
    expect(fill.top, 8);
    expect(fill.left, 16);
    expect(fill.right, phoneSize.width - 16);
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  testWidgets('a section without rows takes no room and shows no title', (tester) async {
    await pump(tester, [
      RowSection(title: 'Empty', rows: const []),
      const SliverToBoxAdapter(child: Text('below')),
    ]);

    expect(find.text('Empty'), findsNothing);
    expect(tester.getTopLeft(find.text('below')).dy, 0);
  });

  testWidgets('a long section builds only the rows on screen', (tester) async {
    final built = <int>{};
    await pump(tester, [
      RowSection.builder(
        title: 'Many',
        rowCount: 1000,
        rowBuilder: (_, index) {
          built.add(index);
          return row('Row $index');
        },
      ),
    ]);

    expect(find.text('Row 0'), findsOneWidget);
    expect(built.length, lessThan(40));
  });

  testWidgets('expandable rows open on a tap and show ink in their shape', (tester) async {
    await pump(tester, [
      SliverToBoxAdapter(child: ExpandableRows(title: 'Paused', rows: [row('Gym')])),
    ]);
    expect(find.text('Gym'), findsNothing);
    final title = rowRect(tester, 'Paused');
    await expectInk(tester, position: title.center, shape: title);

    await tester.tap(find.text('Paused'));
    await tester.pumpAndSettle();
    expect(find.text('Gym'), findsOneWidget);
  });
}
