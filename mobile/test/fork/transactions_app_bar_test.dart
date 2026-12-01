import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/fork_strings.dart';
import 'package:sure_mobile/fork/transactions_app_bar.dart';

class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final _searchController = TextEditingController();
  bool _isSearching = false;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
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
          onQueryChanged: (value) => setState(() => _query = value),
          onToggleSearch: () => setState(() {
            _isSearching = !_isSearching;
            _query = '';
            _searchController.clear();
          }),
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

  group('bank sync status', () {
    Future<void> pumpWithStatus(WidgetTester tester, String? status) async {
      final searchController = TextEditingController();
      addTearDown(searchController.dispose);
      await tester.pumpWidget(MaterialApp(
        home: DefaultTabController(
          length: 1,
          child: Scaffold(
            appBar: TransactionsAppBar(
              isSearching: false,
              searchController: searchController,
              onQueryChanged: (_) {},
              onToggleSearch: () {},
              monthTabs: const TabBar(tabs: [Tab(text: 'Nov')]),
              showMonthTabs: true,
              bankSyncStatus: status,
            ),
          ),
        ),
      ));
    }

    testWidgets('shows the status under the title', (tester) async {
      await pumpWithStatus(tester, ForkStrings.bankSyncing);

      expect(find.text(ForkStrings.transactionsTab), findsOneWidget);
      expect(find.text('Syncing bank…'), findsOneWidget);
    });

    testWidgets('shows only the title without a status', (tester) async {
      await pumpWithStatus(tester, null);

      expect(find.text(ForkStrings.transactionsTab), findsOneWidget);
      expect(find.textContaining('Bank'), findsNothing);
    });

    test('words the age of the last sync', () {
      expect(ForkStrings.bankSyncedAgo(const Duration(seconds: 40)), 'Bank synced just now');
      expect(ForkStrings.bankSyncedAgo(const Duration(minutes: 12)), 'Bank synced 12 min ago');
      expect(ForkStrings.bankSyncedAgo(const Duration(minutes: 135)), 'Bank synced 2 h ago');
    });
  });
}
