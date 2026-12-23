import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/strings/sync_status_strings.dart';
import 'package:sure_mobile/fork/sync_status.dart';
import 'package:sure_mobile/fork/transactions_app_bar.dart';

class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  bool _isSearching = false;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: TransactionsAppBar(
          isSearching: _isSearching,
          searchController: _searchController,
          searchFocus: _searchFocus,
          onQueryChanged: (value) => setState(() => _query = value),
          onToggleSearch: () {
            setState(() {
              _isSearching = !_isSearching;
              _query = '';
              _searchController.clear();
            });
            if (_isSearching) _searchFocus.requestFocus();
          },
          monthTabs: const TabBar(tabs: [Tab(text: 'Oct'), Tab(text: 'Nov')]),
          showMonthTabs: _query.isEmpty,
        ),
      ),
    );
  }
}

void main() {
  Future<void> openSearch(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Harness()));
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();
  }

  bool searchFieldHasFocus(WidgetTester tester) {
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    return editable.widget.focusNode.hasFocus;
  }

  testWidgets('keeps the first typed character when the month tabs hide', (tester) async {
    await openSearch(tester);

    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump();
    expect(find.text('a'), findsOneWidget);
    expect(find.text('Oct'), findsNothing);

    await tester.enterText(find.byType(TextField), 'ab');
    await tester.pump();
    expect(find.text('ab'), findsOneWidget);
    expect(searchFieldHasFocus(tester), isTrue);
  });

  testWidgets('brings the month tabs back on an empty query without losing focus', (tester) async {
    await openSearch(tester);

    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump();
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    expect(find.text('Oct'), findsOneWidget);
    expect(searchFieldHasFocus(tester), isTrue);
  });

  testWidgets('closing search clears the query', (tester) async {
    await openSearch(tester);
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '');
  });

  testWidgets('gives the focus up with the keyboard', (tester) async {
    addTearDown(tester.view.reset);
    await openSearch(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pump();
    expect(searchFieldHasFocus(tester), isTrue);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(searchFieldHasFocus(tester), isFalse);
  });

  group('bank sync status', () {
    Future<void> pumpWithStatus(WidgetTester tester, String? status) async {
      final searchController = TextEditingController();
      final searchFocus = FocusNode();
      addTearDown(searchController.dispose);
      addTearDown(searchFocus.dispose);
      await tester.pumpWidget(MaterialApp(
        home: DefaultTabController(
          length: 1,
          child: Scaffold(
            appBar: TransactionsAppBar(
              isSearching: false,
              searchController: searchController,
              searchFocus: searchFocus,
              onQueryChanged: (_) {},
              onToggleSearch: () {},
              monthTabs: const TabBar(tabs: [Tab(text: 'Nov')]),
              showMonthTabs: true,
              syncStatus: status,
            ),
          ),
        ),
      ));
    }

    testWidgets('shows the status under the title', (tester) async {
      await pumpWithStatus(tester, 'Syncing bank…');

      expect(find.text('Transactions'), findsOneWidget);
      expect(find.text('Syncing bank…'), findsOneWidget);
    });

    testWidgets('shows only the title without a status', (tester) async {
      await pumpWithStatus(tester, null);

      expect(find.text('Transactions'), findsOneWidget);
      expect(find.textContaining('Bank'), findsNothing);
    });

    const strings = SyncStatusStrings(Locale('en'));

    test('words the age of the last sync', () {
      expect(strings.bankSyncedAgo(const Duration(seconds: 40)), 'Bank just now');
      expect(strings.bankSyncedAgo(const Duration(minutes: 12)), 'Bank 12 min ago');
      expect(strings.bankSyncedAgo(const Duration(minutes: 135)), 'Bank 2 h ago');
      expect(strings.sureSyncedAgo(const Duration(hours: 50)), 'Sure 2 d ago');
    });

    group('syncStatusText', () {
      final now = DateTime(2026, 12, 4, 12);

      test('names both the last download from Sure and the last bank sync', () {
        final status = syncStatusText(
          strings: strings,
          surePulledAt: now.subtract(const Duration(minutes: 5)),
          bankSyncedAt: now.subtract(const Duration(hours: 2)),
          bankSyncing: false,
          now: now,
        );

        expect(status, 'Sure 5 min ago · Bank 2 h ago');
      });

      test('says the bank is syncing instead of its last sync', () {
        final status = syncStatusText(
          strings: strings,
          surePulledAt: null,
          bankSyncedAt: now,
          bankSyncing: true,
          now: now,
        );

        expect(status, 'Syncing bank…');
      });

      test('is empty before anything synced', () {
        final status = syncStatusText(
          strings: strings,
          surePulledAt: null,
          bankSyncedAt: null,
          bankSyncing: false,
          now: now,
        );

        expect(status, isNull);
      });
    });
  });
}
