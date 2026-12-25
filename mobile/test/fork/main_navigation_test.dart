import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/sync_banner.dart';
import 'package:sure_mobile/fork/transactions_tab_screen.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/screens/chat_list_screen.dart';
import 'package:sure_mobile/screens/settings_screen.dart';
import 'package:sure_mobile/services/preferences_service.dart';
import 'package:sure_mobile/widgets/sure_logo.dart';

import 'support/app_fonts.dart';
import 'support/phone_harness.dart';
import 'support/tabs_harness.dart';

const _tabs = ['Home', 'Transactions', 'Budgets', 'More'];

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadTabStores();
  });
  setUp(resetTabStorage);

  Finder inHeader(Finder finder) =>
      find.descendant(of: find.byType(AppBar), matching: finder);

  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  bool hidesAmounts(WidgetTester tester) =>
      tester.element(find.byType(NavigationBar)).read<PrivacyProvider>().hidden;

  Future<void> tapAction(WidgetTester tester, {required String tooltip, required String entry}) async {
    final menu = find.byTooltip('More actions');
    if (menu.evaluate().isEmpty) {
      await tester.tap(inHeader(find.byTooltip(tooltip)));
    } else {
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry));
    }
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester) =>
      tapAction(tester, tooltip: 'Settings', entry: 'Settings');

  Future<void> goBackWithSystem(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  for (final (index, tab) in _tabs.indexed) {
    group('the $tab tab', () {
      testWidgets('has one header with its title and the shared actions', (tester) async {
        usePhone(tester);
        await pumpTabs(tester);
        await openTab(tester, tab);

        expect(find.byType(AppBar), findsOneWidget);
        expect(inHeader(find.text(tab)), findsOneWidget);
        expect(find.byType(SureLogo), findsNothing);

        await tapAction(tester, tooltip: 'Toggle privacy', entry: 'Hide amounts');
        expect(hidesAmounts(tester), isTrue);
        await tapAction(tester, tooltip: 'Toggle privacy', entry: 'Show amounts');
        expect(hidesAmounts(tester), isFalse);
      });

      testWidgets('is where the settings lead back to', (tester) async {
        usePhone(tester);
        await pumpTabs(tester);
        await openTab(tester, tab);

        await openSettings(tester);
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        expect(selectedTab(tester), index);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsNothing);
        expect(inHeader(find.text(tab)), findsOneWidget);

        await openSettings(tester);
        await goBackWithSystem(tester);
        expect(find.byType(SettingsScreen), findsNothing);
        expect(inHeader(find.text(tab)), findsOneWidget);
      });

      testWidgets('says under its header that the phone is offline', (tester) async {
        usePhone(tester);
        await pumpTabs(tester, isOnline: false);
        await openTab(tester, tab);

        expect(find.byType(SyncBanner), findsOneWidget);
        final banner = tester.getRect(find.byType(SyncBanner));
        expect(banner.height, greaterThan(0));
        expect(banner.top, tester.getRect(find.byType(AppBar)).bottom);
      });
    });
  }

  testWidgets('back leaves the app from a tab, but not from the settings', (tester) async {
    usePhone(tester);
    await pumpTabs(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(await navigator.maybePop(), isFalse);

    await openSettings(tester);
    expect(await navigator.maybePop(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(await navigator.maybePop(), isFalse);
  });

  testWidgets('back closes the search only while Transactions is on screen', (tester) async {
    usePhone(tester);
    await pumpTabs(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final searchField = find.descendant(
      of: find.byType(TransactionsTabScreen, skipOffstage: false),
      matching: find.byType(TextField, skipOffstage: false),
      skipOffstage: false,
    );
    await openTab(tester, 'Transactions');
    await tester.tap(find.byTooltip('Search transactions'));
    await tester.pumpAndSettle();

    await openTab(tester, 'Budgets');
    expect(await navigator.maybePop(), isFalse);
    expect(searchField, findsOneWidget);

    await openTab(tester, 'Transactions');
    await openSettings(tester);
    await goBackWithSystem(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(searchField, findsOneWidget);

    await goBackWithSystem(tester);
    expect(searchField, findsNothing);
    expect(await navigator.maybePop(), isFalse);
  });

  testWidgets('choosing a tab closes the settings', (tester) async {
    usePhone(tester);
    await pumpTabs(tester);
    await openSettings(tester);

    await openTab(tester, 'Home');
    expect(find.byType(SettingsScreen), findsNothing);
    expect(inHeader(find.text('Home')), findsOneWidget);

    await openSettings(tester);
    await openTab(tester, 'More');
    expect(inHeader(find.text('More')), findsOneWidget);
    expect(selectedTab(tester), 3);
  });

  testWidgets('a tab keeps its place while another one or the settings are open', (tester) async {
    usePhone(tester);
    await pumpTabs(tester);
    await openTab(tester, 'More');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final place = tester.getRect(find.text('Categories'));

    await openTab(tester, 'Budgets');
    await openTab(tester, 'More');
    expect(tester.getRect(find.text('Categories')), place);

    await openSettings(tester);
    await goBackWithSystem(tester);
    expect(tester.getRect(find.text('Categories')), place);
  });

  testWidgets('a group of accounts on Home folds on a target of 48 px', (tester) async {
    usePhone(tester);
    await PreferencesService.instance.setGroupByType(true);
    await pumpTabs(tester);
    final header =
        find.ancestor(of: find.text('Bank Account').first, matching: find.byType(InkWell));

    expect(tester.getSize(header).height, greaterThanOrEqualTo(48));
    expect(find.text('Account checking'), findsOneWidget);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('Account checking'), findsNothing);
  });

  testWidgets('Home follows the settings when they close', (tester) async {
    usePhone(tester);
    await pumpTabs(tester);
    // Each account names its type, and a group does once more
    expect(find.text('Bank Account'), findsNWidgets(2));

    await openSettings(tester);
    await tester.scrollUntilVisible(
      find.text('Group by Account Type'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Group by Account Type'));
    await tester.pumpAndSettle();
    await goBackWithSystem(tester);
    expect(find.text('Bank Account'), findsNWidgets(3));
  });

  testWidgets('searching transactions keeps the focus and the text', (tester) async {
    usePhone(tester);
    await pumpTabs(tester, isOnline: false);
    await openTab(tester, 'Transactions');
    await tester.tap(find.byTooltip('Search transactions'));
    await tester.pumpAndSettle();

    for (final query in ['r', 're', '']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, query);
      expect(field.focusNode?.hasFocus, isTrue);
    }
  });

  testWidgets('the assistant opened from More has a header without the actions of the tabs',
      (tester) async {
    usePhone(tester);
    await pumpTabs(tester, isOnline: false);
    await openTab(tester, 'More');
    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();

    expect(find.byType(ChatListScreen), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.byTooltip('Settings'), findsNothing);
    expect(find.byTooltip('Toggle privacy'), findsNothing);
    expect(find.text('You are offline'), findsNothing);
  });

  group('the intro layout', () {
    testWidgets('leads to the settings and back', (tester) async {
      usePhone(tester);
      await pumpTabs(tester, isIntroLayout: true);
      expect(find.byType(AppBar), findsOneWidget);
      expect(inHeader(find.text('Intro')), findsOneWidget);

      await openSettings(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await goBackWithSystem(tester);
      expect(inHeader(find.text('Intro')), findsOneWidget);
    });

    testWidgets('opens the assistant, from which the settings lead back to it', (tester) async {
      usePhone(tester);
      await pumpTabs(tester, isIntroLayout: true);
      await openTab(tester, 'Assistant');
      expect(selectedTab(tester), 1);
      expect(inHeader(find.text('Chats')), findsOneWidget);

      await openSettings(tester);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(inHeader(find.text('Chats')), findsOneWidget);
    });

    for (final tab in ['Intro', 'Assistant']) {
      testWidgets('has one header with the banner under it ($tab)', (tester) async {
        usePhone(tester);
        await pumpTabs(tester, isIntroLayout: true, isOnline: false);
        await openTab(tester, tab);
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.byType(SyncBanner), findsOneWidget);
        final banner = tester.getRect(find.byType(SyncBanner));
        expect(banner.height, greaterThan(0));
        expect(banner.top, tester.getRect(find.byType(AppBar)).bottom);
      });
    }
  });

  for (final tab in _tabs) {
    testWidgets('the header of $tab fits a small phone with large German text', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpTabs(tester, locale: const Locale('de'), isOnline: false);
      await openTab(
        tester,
        switch (tab) { 'Home' => 'Start', 'Transactions' => 'Transaktionen', 'More' => 'Mehr', _ => tab },
      );
      expect(tester.takeException(), isNull);
    });
  }
}
