import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/screens/log_viewer_screen.dart';
import 'package:sure_mobile/services/log_service.dart';

import '../support/ink.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  final log = LogService.instance;
  setUp(log.clear);
  tearDown(log.clear);

  Future<void> open(WidgetTester tester, {required int entries}) async {
    for (var i = 0; i < entries; i++) {
      log.info('Test', 'entry $i');
    }
    usePhone(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: log, child: phoneApp(const LogViewerScreen())),
    );
    await tester.pumpAndSettle();
  }

  Finder entry(String text) => find.text('[Test] $text').hitTestable();

  testWidgets('follows the newest entry until that is turned off', (tester) async {
    await open(tester, entries: 60);
    expect(find.text('[LogViewer] Log viewer screen opened').hitTestable(), findsOneWidget);
    expect(entry('entry 0'), findsNothing);

    log.info('Test', 'while following');
    await tester.pumpAndSettle();
    expect(entry('while following'), findsOneWidget);
    final end = tester.getRect(find.byType(ListTile).last).bottom;
    expect(end, lessThanOrEqualTo(phoneSize.height - navigationBarHeight));

    await tester.tap(find.byIcon(Icons.lock_open));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      log.info('Test', 'while reading $i');
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('[Test] while following')).bottom, lessThan(end));
    expect(entry('while reading 4'), findsNothing);
  });

  testWidgets('shows only the chosen level, and says when there is nothing', (tester) async {
    await open(tester, entries: 1);
    Future<void> choose(String level) async {
      await tester.tap(find.byIcon(Icons.filter_list));
      await tester.pumpAndSettle();
      await tester.tap(find.text(level).last);
      await tester.pumpAndSettle();
    }

    log.error('Test', 'broken');
    await choose('Error');
    expect(entry('broken'), findsOneWidget);
    expect(entry('entry 0'), findsNothing);

    await choose('Debug');
    expect(find.byIcon(Icons.text_snippet_outlined), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('the filter takes taps on 48 px and shows its ink there', (tester) async {
    await open(tester, entries: 1);
    final filter = tester.getRect(
      find.ancestor(of: find.byIcon(Icons.filter_list), matching: find.byType(InkWell)),
    );
    expect(filter.height, 48);
    await expectInk(tester, position: filter.center, shape: filter);
  });
}
