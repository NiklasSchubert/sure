import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/fork/bank_sync_controller.dart';
import 'package:sure_mobile/fork/bank_sync_service.dart';
import 'package:sure_mobile/fork/collapsing_page.dart';
import 'package:sure_mobile/fork/system_bar_inset.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/ink.dart';
import 'support/app_fonts.dart';

const _statusBar = 24.0;
const _navigationBar = 48.0;
const _tallScreen = Size(400, 900);

class _JustSynced extends BankSyncController {
  _JustSynced()
      : super(
          service: BankSyncService(),
          accessToken: () async => null,
          refreshData: () async {},
          isOnline: () => false,
        );

  @override
  DateTime get lastSyncedAt => DateTime.now();
}

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = _tallScreen,
    double textScale = 1,
    Brightness brightness = Brightness.light,
    bool isPushed = false,
    double left = 0,
    double right = 0,
    double keyboard = 0,
  }) async {
    FakeViewPadding padding({required double bottom}) =>
        FakeViewPadding(left: left, top: _statusBar, right: right, bottom: bottom);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..padding = padding(bottom: keyboard > 0 ? 0 : _navigationBar)
      ..viewPadding = padding(bottom: _navigationBar)
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.fromAccent(const Color(0xFF1B7F5C), brightness),
        home: isPushed ? const Scaffold(body: Text('Behind')) : page,
      ),
    );
    if (!isPushed) return;
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => page));
    await tester.pumpAndSettle();
  }

  Widget rows([int count = 40]) => PageList(
        children: [for (var i = 0; i < count; i++) SizedBox(height: 50, child: Text('Row $i'))],
      );

  double headerHeight(WidgetTester tester) =>
      tester.getSize(find.byType(AppBar)).height - _statusBar;

  Future<void> collapse(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
  }

  Color headerColor(WidgetTester tester) => tester
      .widget<ColoredBox>(
        find.descendant(of: find.byType(AppBar), matching: find.byType(ColoredBox)).first,
      )
      .color;

  group('the open header', () {
    for (final (screenHeight, expected) in [
      (640.0, 110.0),
      (700.0, 110.0),
      (777.5, 155.0),
      (855.0, 200.0),
      (1000.0, 200.0),
    ]) {
      testWidgets('is $expected high on a screen of $screenHeight', (tester) async {
        await pump(
          tester,
          CollapsingPage(title: 'Tags', slivers: [rows()]),
          size: Size(400, screenHeight),
        );
        expect(headerHeight(tester), closeTo(expected, 0.01));
        await collapse(tester);
        expect(headerHeight(tester), 56);
      });
    }

    testWidgets('stays compact with large text and keeps the title below the buttons',
        (tester) async {
      await pump(
        tester,
        CollapsingPage(title: 'Tags', slivers: [rows()]),
        textScale: 2,
        isPushed: true,
      );
      expect(headerHeight(tester), inInclusiveRange(110, 130));
      expect(
        tester.getRect(find.text('Tags')).top,
        greaterThanOrEqualTo(tester.getRect(find.byIcon(Icons.arrow_back)).bottom),
      );

      await collapse(tester);
      final bar = tester.getRect(find.byType(AppBar));
      final title = tester.getRect(find.text('Tags'));
      expect(title.top, greaterThanOrEqualTo(_statusBar));
      expect(title.bottom, lessThanOrEqualTo(bar.bottom));
      expect(tester.takeException(), isNull);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('fades to its own color while it shrinks (${brightness.name})', (tester) async {
      await pump(
        tester,
        CollapsingPage(title: 'Tags', slivers: [rows()]),
        brightness: brightness,
      );
      final theme = Theme.of(tester.element(find.byType(CustomScrollView)));
      expect(headerColor(tester), theme.scaffoldBackgroundColor);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -72));
      await tester.pump();
      expect(
        headerColor(tester),
        isNot(anyOf(theme.scaffoldBackgroundColor, theme.colorScheme.secondaryContainer)),
      );

      await collapse(tester);
      expect(headerColor(tester), theme.colorScheme.secondaryContainer);
    });
  }

  testWidgets('the title shrinks and moves between the buttons', (tester) async {
    await pump(
      tester,
      CollapsingPage(
        title: 'A title that is much too long for the bar',
        actions: [
          for (final icon in [Icons.edit, Icons.settings])
            IconButton(onPressed: () {}, icon: Icon(icon)),
        ],
        slivers: [rows()],
      ),
      isPushed: true,
    );
    final title = find.textContaining('A title');
    final open = tester.getRect(title);
    expect(open.left, 16);
    expect(open.right, lessThanOrEqualTo(_tallScreen.width - 16 + 0.01));
    expect(open.top, greaterThan(tester.getRect(find.byIcon(Icons.edit)).bottom));

    await collapse(tester);
    final collapsed = tester.getRect(title);
    expect(collapsed.height, lessThan(open.height));
    expect(collapsed.left, greaterThan(tester.getRect(find.byType(BackButton)).right));
    expect(
      collapsed.right,
      lessThanOrEqualTo(tester.getRect(find.widgetWithIcon(IconButton, Icons.edit)).left),
    );
    expect(collapsed.center.dy, closeTo(_statusBar + 28, 1));
  });

  group('the title', () {
    const barSize = 22.0;
    const longTitle = 'Ausgaben im Vergleich';

    double fontSize(WidgetTester tester, String title) {
      final text = find.text(title);
      return barSize * tester.getRect(text).height / tester.getSize(text).height;
    }

    bool isCutOff(WidgetTester tester, String title) {
      final text = tester.renderObject<RenderBox>(find.text(title));
      return text.size.width < text.getMaxIntrinsicWidth(double.infinity) - 0.01;
    }

    for (final (name, size, textScale, expected) in [
      ('a tall screen', _tallScreen, 1.0, 33.0),
      ('a small screen', const Size(360, 640), 1.0, 25.3),
      ('large text', _tallScreen, 1.3, 25.3),
    ]) {
      testWidgets('is $expected large on $name and 22 in the bar', (tester) async {
        await pump(
          tester,
          CollapsingPage(title: 'Tags', slivers: [rows()]),
          size: size,
          textScale: textScale,
        );
        expect(fontSize(tester, 'Tags'), closeTo(expected, 0.01));
        await collapse(tester);
        expect(fontSize(tester, 'Tags'), closeTo(22, 0.01));
      });
    }

    testWidgets('is smaller instead of cut off when it is long', (tester) async {
      await pump(
        tester,
        CollapsingPage(title: longTitle, slivers: [rows()]),
        size: const Size(320, 900),
      );
      expect(fontSize(tester, longTitle), inExclusiveRange(22, 33));
      expect(isCutOff(tester, longTitle), isFalse);
      expect(tester.getRect(find.text(longTitle)).right, closeTo(320 - 16, 0.01));
    });

    testWidgets('is cut off once it would get too small', (tester) async {
      const title = '$longTitle $longTitle $longTitle';
      await pump(tester, CollapsingPage(title: title, slivers: [rows()]));
      expect(fontSize(tester, title), closeTo(22 * 0.8, 0.01));
      expect(isCutOff(tester, title), isTrue);
    });
  });

  testWidgets('in landscape everything keeps clear of the sides, once', (tester) async {
    await pump(
      tester,
      CollapsingPage(
        title: 'Tags',
        actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.edit))],
        belowHeader: const SafeArea(child: SizedBox(height: 30, child: Text('Busy'))),
        bottomBar: const SizedBox(height: 60, width: double.infinity, child: Text('Save')),
        slivers: [
          PageList(
            children: [
              const SizedBox(height: 50, child: Text('Row')),
              const SafeArea(child: SizedBox(height: 50, child: Text('Safe row'))),
              ListTile(title: const Text('Tile'), onTap: () {}),
            ],
          ),
        ],
      ),
      size: const Size(900, 400),
      left: 40,
      right: 48,
    );
    expect(tester.getRect(find.text('Tags')).left, 40 + 16);
    expect(tester.getRect(find.byIcon(Icons.edit)).right, lessThan(900 - 48));
    for (final text in ['Busy', 'Row', 'Safe row', 'Save']) {
      final box = tester.getRect(find.widgetWithText(SizedBox, text));
      expect((box.left, box.right), (40, 900 - 48), reason: text);
    }
    expect(tester.getRect(find.text('Tile')).left, 40 + 16);
  });

  testWidgets('the actions work, open and collapsed', (tester) async {
    var taps = 0;
    await pump(
      tester,
      CollapsingPage(
        title: 'Tags',
        actions: [IconButton(onPressed: () => taps++, icon: const Icon(Icons.edit))],
        slivers: [rows()],
      ),
    );
    await tester.tap(find.byIcon(Icons.edit));
    await collapse(tester);
    await tester.tap(find.byIcon(Icons.edit));
    expect(taps, 2);
  });

  testWidgets('an action without a surface of its own shows its ink, open and collapsed',
      (tester) async {
    await pump(
      tester,
      CollapsingPage(
        title: 'Tags',
        actions: [InkWell(onTap: () {}, child: const SizedBox.square(dimension: 48))],
        slivers: [rows()],
      ),
    );
    Future<void> expectActionInk() {
      final action = tester.getRect(find.byType(InkWell));
      return expectInk(tester, position: action.center, shape: action, isRounded: false);
    }

    await expectActionInk();
    await collapse(tester);
    await expectActionInk();
  });

  group('the back button', () {
    testWidgets('leaves a pushed page', (tester) async {
      await pump(tester, CollapsingPage(title: 'Tags', slivers: [rows()]), isPushed: true);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Behind'), findsOneWidget);
    });

    testWidgets('is missing where there is nowhere to go', (tester) async {
      await pump(tester, CollapsingPage(title: 'Tags', slivers: [rows()]));
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('calls the page that is no route of its own', (tester) async {
      var isLeft = false;
      await pump(
        tester,
        CollapsingPage(title: 'Tags', onBack: () => isLeft = true, slivers: [rows()]),
      );
      await tester.tap(find.byType(BackButton));
      expect(isLeft, isTrue);
    });
  });

  testWidgets('shows the sync status under the title', (tester) async {
    final bankSync = _JustSynced();
    addTearDown(bankSync.dispose);
    await pump(
      tester,
      ChangeNotifierProvider<BankSyncController>.value(
        value: bankSync,
        child: CollapsingPage(title: 'Tags', slivers: [rows()]),
      ),
      size: const Size(320, 640),
    );
    final status = find.text('Bank just now');
    expect(
      tester.getRect(status).top,
      greaterThanOrEqualTo(tester.getRect(find.text('Tags')).bottom - 0.01),
    );
    expect(tester.getRect(status).bottom, lessThan(_statusBar + 110));

    await collapse(tester);
    expect(tester.getRect(status).bottom, lessThanOrEqualTo(_statusBar + 56));
  });

  testWidgets('what is below the header stays there', (tester) async {
    Widget page({required bool isBusy}) => CollapsingPage(
          title: 'Tags',
          belowHeader: isBusy ? const SizedBox(height: 30, child: Text('Busy')) : null,
          slivers: [rows()],
        );
    await pump(tester, page(isBusy: true));
    expect(tester.getRect(find.text('Busy')).top, _statusBar + 200);
    await collapse(tester);
    expect(tester.getRect(find.text('Busy')).top, _statusBar + 56);

    final row = find.text('Row 10');
    final before = tester.getRect(row).top;
    await pump(tester, page(isBusy: false));
    expect(find.text('Busy'), findsNothing);
    expect(tester.getRect(row).top, before - 30, reason: 'Still scrolled');
  });

  group('pulling down', () {
    testWidgets('refreshes below the header, even with little content', (tester) async {
      var refreshes = 0;
      await pump(
        tester,
        CollapsingPage(title: 'Tags', onRefresh: () async => refreshes++, slivers: [rows(1)]),
      );
      await tester.fling(find.text('Row 0'), const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getRect(find.byType(RefreshProgressIndicator)).top,
        greaterThanOrEqualTo(_statusBar + 200),
      );
      await tester.pumpAndSettle();
      expect(refreshes, 1);
    });

    testWidgets('does nothing without a refresh, and keeps the place in the list',
        (tester) async {
      await pump(
        tester,
        CollapsingPage(title: 'Tags', onRefresh: () async {}, slivers: [rows()]),
      );
      await collapse(tester);
      final place = tester.getRect(find.text('Row 10'));

      await pump(tester, CollapsingPage(title: 'Tags', slivers: [rows()]));
      expect(tester.getRect(find.text('Row 10')), place);
      await tester.fling(find.text('Row 10'), const Offset(0, 800), 1000);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
    });
  });

  group('the end of the content', () {
    Future<double> endOf(WidgetTester tester, CollapsingPage page) async {
      await pump(tester, page);
      await tester.scrollUntilVisible(find.text('Row 39'), 500);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      return tester.getRect(find.widgetWithText(SizedBox, 'Row 39')).bottom;
    }

    testWidgets('clears the navigation bar', (tester) async {
      final end = await endOf(tester, CollapsingPage(title: 'Tags', slivers: [rows()]));
      expect(end, _tallScreen.height - _navigationBar);
    });

    testWidgets('clears a floating button', (tester) async {
      final end = await endOf(
        tester,
        CollapsingPage(
          title: 'Tags',
          floatingActionButton: FloatingActionButton(onPressed: () {}),
          slivers: [rows()],
        ),
      );
      expect(end, _tallScreen.height - _navigationBar - floatingButtonClearance);
      expect(end, lessThan(tester.getRect(find.byType(FloatingActionButton)).top));
    });

    testWidgets('ends at a bottom bar', (tester) async {
      final end = await endOf(
        tester,
        CollapsingPage(
          title: 'Tags',
          bottomBar: const SafeArea(child: SizedBox(height: 60, child: Text('Save'))),
          slivers: [rows()],
        ),
      );
      expect(end, _tallScreen.height - _navigationBar - 60);
    });
  });

  group('a form', () {
    const keyboard = 300.0;

    Widget form(GlobalKey<FormState> key) => Form(
          key: key,
          child: CollapsingPage(
            title: 'New tag',
            bottomBar: const SizedBox(height: 60, child: Text('Save')),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    for (var i = 0; i < 40; i++)
                      TextFormField(
                        key: ValueKey(i),
                        validator: (_) => i == 0 ? 'Missing' : null,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );

    testWidgets('has its button above the system bar and above the keyboard', (tester) async {
      final key = GlobalKey<FormState>();
      await pump(tester, form(key));
      double buttonBottom() => tester.getRect(find.widgetWithText(SizedBox, 'Save')).bottom;
      expect(buttonBottom(), _tallScreen.height - _navigationBar);

      await pump(tester, form(key), keyboard: keyboard);
      expect(buttonBottom(), _tallScreen.height - keyboard);
      expect(
        tester.getRect(find.byType(CustomScrollView)).bottom,
        _tallScreen.height - keyboard - 60,
      );
    });

    testWidgets('validates a field that is scrolled far away', (tester) async {
      final key = GlobalKey<FormState>();
      await pump(tester, form(key));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(key.currentState?.validate(), isFalse);
    });
  });

  testWidgets('a sliver keeps its state by its key, also by a global one', (tester) async {
    final globalKey = GlobalKey();
    Widget page({required bool hasHint}) => CollapsingPage(
          title: 'Tags',
          slivers: [
            if (hasHint) const SliverToBoxAdapter(child: Text('Hint')),
            const SliverToBoxAdapter(key: ValueKey('local'), child: TextField(key: Key('one'))),
            SliverToBoxAdapter(key: globalKey, child: const TextField(key: Key('two'))),
          ],
        );
    await pump(tester, page(hasHint: false));
    await tester.enterText(find.byKey(const Key('one')), 'local');
    await tester.enterText(find.byKey(const Key('two')), 'global');

    await pump(tester, page(hasHint: true));
    expect(tester.takeException(), isNull);
    expect(find.text('local'), findsOneWidget);
    expect(find.text('global'), findsOneWidget);
  });

  group('PageFill', () {
    ScrollPosition position(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    testWidgets('centers its child in what is left, with nothing to scroll', (tester) async {
      await pump(
        tester,
        const CollapsingPage(title: 'Tags', slivers: [PageFill(child: Text('Nothing here'))]),
      );
      const top = _statusBar + 200;
      final bottom = _tallScreen.height - _navigationBar;
      expect(tester.getCenter(find.text('Nothing here')).dy, closeTo((top + bottom) / 2, 0.5));
      expect(position(tester).maxScrollExtent, 0);
    });

    testWidgets('scrolls when its child needs more', (tester) async {
      await pump(
        tester,
        const CollapsingPage(title: 'Tags', slivers: [PageFill(child: SizedBox(height: 2000))]),
      );
      expect(position(tester).maxScrollExtent, greaterThan(1000));
    });
  });

  testWidgets('a long list builds only what is near the screen', (tester) async {
    final built = <int>{};
    await pump(
      tester,
      CollapsingPage(
        title: 'Tags',
        slivers: [
          SliverList.builder(
            itemCount: 5000,
            itemBuilder: (_, index) {
              built.add(index);
              return SizedBox(height: 50, child: Text('Row $index'));
            },
          ),
        ],
      ),
    );
    expect(built.length, lessThan(40));
  });

  testWidgets('a screen reader goes from back over the title to the actions', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      CollapsingPage(
        title: 'Tags',
        actions: [
          IconButton(tooltip: 'Edit', onPressed: () {}, icon: const Icon(Icons.edit)),
          IconButton(tooltip: 'Settings', onPressed: () {}, icon: const Icon(Icons.settings)),
        ],
        slivers: [rows()],
      ),
      isPushed: true,
    );
    List<String> readOut() => tester.semantics
        .simulatedAccessibilityTraversal()
        .map((node) => node.label.isEmpty ? node.tooltip : node.label)
        .take(4)
        .toList();
    const expected = ['Back', 'Tags', 'Edit', 'Settings'];

    expect(readOut(), expected);
    await collapse(tester);
    expect(readOut(), expected);
    semantics.dispose();
  });

  testWidgets('only the title is a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      CollapsingPage(
        title: 'Tags',
        actions: [IconButton(tooltip: 'Edit', onPressed: () {}, icon: const Icon(Icons.edit))],
        slivers: [rows()],
      ),
      isPushed: true,
    );
    expect(tester.getSemantics(find.text('Tags')), containsSemantics(label: 'Tags', isHeader: true));
    expect(
      tester.getSemantics(find.byTooltip('Edit')),
      containsSemantics(tooltip: 'Edit', isButton: true, isHeader: false),
    );
    semantics.dispose();
  });
}
