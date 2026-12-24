import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_icon_picker.dart';

const _screenKey = Key('screen');

/// The colors on screen at [positions].
Future<List<Color>> _colorsAt(WidgetTester tester, List<Offset> positions) async {
  final screen = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screenKey));
  final colors = await tester.runAsync(() async {
    final image = await screen.toImage();
    final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    image.dispose();

    return [
      for (final position in positions)
        _colorOf(pixels!, (position.dy.floor() * width + position.dx.floor()) * 4),
    ];
  });
  return colors!;
}

Color _colorOf(ByteData pixels, int offset) => Color.fromARGB(
      pixels.getUint8(offset + 3),
      pixels.getUint8(offset),
      pixels.getUint8(offset + 1),
      pixels.getUint8(offset + 2),
    );

double _contrast(Color a, Color b) {
  final luminances = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (luminances.last + 0.05) / (luminances.first + 0.05);
}

void main() {
  String? picked;
  var isClosed = false;

  setUp(() {
    picked = null;
    isClosed = false;
  });

  Future<void> open(WidgetTester tester, {String? selected, ThemeData? theme}) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _screenKey,
        child: MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                picked = await showCategoryIconPicker(context, selected: selected);
                isClosed = true;
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('offers the icons on tiles and returns the Lucide name', (tester) async {
    await open(tester);

    final tiles = tester.widgetList<CategoryIconTile>(find.byType(CategoryIconTile));
    expect(tiles.map((tile) => tile.iconName), categoryIcons.take(tiles.length));

    await tester.tap(find.byTooltip('ambulance'));
    await tester.pumpAndSettle();

    expect(picked, 'ambulance');
  });

  testWidgets('marks only the selected icon', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, selected: 'apple');

    expect(
      tester.getSemantics(find.byTooltip('apple')),
      containsSemantics(isSelected: true, isButton: true),
    );
    expect(
      tester.getSemantics(find.byTooltip('award')),
      containsSemantics(isSelected: false, isButton: true),
    );
    semantics.dispose();
  });

  for (final brightness in Brightness.values) {
    for (final seed in [Colors.blue, Colors.amber, Colors.green, Colors.grey]) {
      testWidgets('the ring stands out in ${brightness.name} mode with seed $seed', (tester) async {
        final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
        await open(tester, selected: 'apple', theme: ThemeData(colorScheme: scheme));

        final leftEdge = tester.getRect(find.byTooltip('apple')).centerLeft;
        final otherLeftEdge = tester.getRect(find.byTooltip('award')).centerLeft;
        final [sheet, ring, gap, tile, unselected] = await _colorsAt(tester, [
          leftEdge - const Offset(3, 0),
          leftEdge + const Offset(1, 0),
          leftEdge + const Offset(4, 0),
          leftEdge + const Offset(7, 0),
          otherLeftEdge + const Offset(1, 0),
        ]);

        expect(_contrast(ring, sheet), greaterThanOrEqualTo(3));
        expect(gap, sheet);
        expect(tile, isNot(sheet));
        expect(unselected, sheet);
      });
    }

    testWidgets('a press and the focus show on the tile in ${brightness.name} mode', (tester) async {
      final scheme = ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness);
      await open(tester, theme: ThemeData(colorScheme: scheme));

      final choice = tester.getRect(find.byTooltip('ambulance'));
      final besideIcon = [choice.centerLeft + const Offset(8, 0)];
      final [resting] = await _colorsAt(tester, besideIcon);

      final gesture = await tester.startGesture(choice.center);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 300));
      final [pressed] = await _colorsAt(tester, besideIcon);
      await gesture.cancel();
      await tester.pumpAndSettle();
      final [released] = await _colorsAt(tester, besideIcon);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final [focused] = await _colorsAt(tester, besideIcon);

      expect(released, resting);
      expect(_contrast(pressed, resting), greaterThan(1.3));
      expect(_contrast(focused, resting), greaterThan(1.3));
    });
  }

  testWidgets('closing the sheet picks nothing', (tester) async {
    await open(tester, selected: 'apple');
    expect(isClosed, isFalse);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(isClosed, isTrue);
    expect(picked, isNull);
  });
}
