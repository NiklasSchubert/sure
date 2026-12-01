import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
