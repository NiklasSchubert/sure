import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_colors.dart';
import 'package:sure_mobile/fork/category_form_screen.dart';
import 'package:sure_mobile/fork/category_icon_picker.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/theme/sure_theme.dart';

const _namesWithLineIcon = {
  'barcode', 'bluetooth', 'circle-dollar-sign', 'percent', 'pie-chart', 'power', 'trending-up',
  'unplug',
};
const _namesWithLineIconInDarkMode = {'gamepad-2', 'graduation-cap', 'plug', 'users'};
const _orange = Color(0xFFE99537);
const _white = Color(0xFFFFFFFF);

// Category.default_categories of the web
const _defaultCategoryColors = [
  '#22c55e', '#f97316', '#407706', '#3b82f6', '#0ea5e9', '#2563eb', '#a855f7', '#4da568',
  '#14b8a6', '#d97706', '#b45309', '#eab308', '#6366f1', '#0284c7', '#10b981', '#61c9ea',
  '#dc2626', '#e11d48', '#7c3aed', '#6b7280', '#059669', '#0d9488',
];

String _colorAsset(String name) => 'assets/icons/fluent/$name.svg';
String _lineAsset(String name) => 'assets/icons/lucide/$name.svg';

Set<String> _iconNamesIn(String directory) => Directory(directory)
    .listSync()
    .map((file) => file.uri.pathSegments.last)
    .where((fileName) => fileName.endsWith('.svg'))
    .map((fileName) => fileName.replaceFirst('.svg', ''))
    .toSet();

/// The colors in the source of an icon, white signs aside.
Set<Color> _ownColors(String name) {
  final source = File(_colorAsset(name)).readAsStringSync();
  return RegExp('#[0-9A-Fa-f]{6}')
      .allMatches(source)
      .map((match) => parseHexColor(match.group(0))!)
      .toSet();
}

Map<String, Color> _flatIcons() => {
      for (final name in _iconNamesIn('assets/icons/fluent'))
        if (_ownColors(name).length == 1) name: _ownColors(name).single,
    };

/// The pixels an icon draws at 32 x 32, as red, green, blue and alpha.
Future<ByteData> _drawnPixels(BytesLoader icon) async {
  const edge = 32;
  final picture = await vg.loadPicture(icon, null);
  final image = await picture.picture.toImage(edge, edge);
  final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  picture.picture.dispose();
  image.dispose();

  return pixels!;
}

/// How many of the pixels an icon draws at 32 x 32 are visible.
Future<int> _countDrawnPixels(String asset) async {
  final pixels = await _drawnPixels(SvgAssetLoader(asset));
  final alphas = [for (var i = 3; i < pixels.lengthInBytes; i += 4) pixels.getUint8(i)];
  return alphas.where((alpha) => alpha > 0).length;
}

/// The colors of the opaque pixels an icon draws, the most frequent one first.
Future<List<Color>> _drawnColors(BytesLoader icon) async {
  final pixels = await _drawnPixels(icon);
  final counts = <Color, int>{};
  for (var i = 0; i < pixels.lengthInBytes; i += 4) {
    if (pixels.getUint8(i + 3) < 255) continue;
    final color = Color.fromARGB(
      255,
      pixels.getUint8(i),
      pixels.getUint8(i + 1),
      pixels.getUint8(i + 2),
    );
    counts.update(color, (count) => count + 1, ifAbsent: () => 1);
  }
  return [...counts.keys]..sort((a, b) => counts[b]!.compareTo(counts[a]!));
}

void main() {
  Future<void> pump(WidgetTester tester, Widget avatar, {Brightness brightness = Brightness.light}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: brightness == Brightness.dark ? SureTheme.dark : SureTheme.light,
          themeAnimationDuration: Duration.zero,
          home: Center(child: avatar),
        ),
      );

  SvgPicture picture(WidgetTester tester) => tester.widget<SvgPicture>(find.byType(SvgPicture));

  String shownAsset(WidgetTester tester) =>
      (picture(tester).bytesLoader as SvgAssetLoader).assetName;

  BoxDecoration tile(WidgetTester tester) {
    final container = tester.widget<Container>(
      find.descendant(of: find.byType(CategoryIconTile), matching: find.byType(Container)),
    );
    return container.decoration! as BoxDecoration;
  }

  models.Category category({String? icon, String? color = '#e99537'}) =>
      models.Category(id: '1', name: 'Food', color: color, icon: icon);

  for (final brightness in Brightness.values) {
    testWidgets('every icon the web offers has its own picture in ${brightness.name} mode',
        (tester) async {
      final namesWithLineIcon = {
        ..._namesWithLineIcon,
        if (brightness == Brightness.dark) ..._namesWithLineIconInDarkMode,
      };
      final pictures = <String>{};

      for (final name in categoryIcons) {
        await pump(tester, CategoryAvatar(category: category(icon: name)), brightness: brightness);

        final asset = shownAsset(tester);
        expect(asset, namesWithLineIcon.contains(name) ? _lineAsset(name) : _colorAsset(name));
        final isNewPicture = pictures.add(File(asset).readAsStringSync());
        expect(isNewPicture, isTrue, reason: '$name looks like another icon');
      }
    });
  }

  testWidgets('an icon too dark for a dark tile switches with the brightness', (tester) async {
    final avatar = CategoryAvatar(category: category(icon: 'users'));

    await pump(tester, avatar);
    expect(shownAsset(tester), _colorAsset('users'));

    await pump(tester, avatar, brightness: Brightness.dark);
    expect(shownAsset(tester), _lineAsset('users'));
    final tone = categoryTone(_orange, Brightness.dark);
    expect(picture(tester).colorFilter, ColorFilter.mode(tone, BlendMode.srcIn));

    await pump(tester, avatar);
    expect(shownAsset(tester), _colorAsset('users'));
  });

  testWidgets('every bundled icon is reachable by its name', (tester) async {
    final colorIcons = _iconNamesIn('assets/icons/fluent');
    final lineIcons = _iconNamesIn('assets/icons/lucide');

    for (final name in {...colorIcons, ...lineIcons}) {
      await pump(tester, CategoryAvatar(category: category(icon: name)));

      final expected = colorIcons.contains(name) ? _colorAsset(name) : _lineAsset(name);
      expect(shownAsset(tester), expected);
    }
  });

  testWidgets('every color icon draws something', (tester) async {
    await tester.runAsync(() async {
      for (final name in _iconNamesIn('assets/icons/fluent')) {
        expect(await _countDrawnPixels(_colorAsset(name)), greaterThan(50), reason: name);
      }
    });
  });

  test('the color icons use only what the app can draw', () {
    const drawable = {'svg', 'path', 'rect', 'circle', 'ellipse'};

    for (final name in _iconNamesIn('assets/icons/fluent')) {
      final source = File(_colorAsset(name)).readAsStringSync();
      final elements = RegExp(r'<([a-zA-Z]+)').allMatches(source).map((match) => match.group(1));
      expect(drawable.containsAll(elements), isTrue, reason: name);
    }
  });

  testWidgets('a color icon keeps its colors, a line icon takes a readable tone', (tester) async {
    await pump(tester, CategoryAvatar(category: category(icon: 'pizza')));
    expect(picture(tester).colorFilter, isNull);

    await pump(tester, CategoryAvatar(category: category(icon: 'percent')));
    final tone = categoryTone(_orange, Brightness.light);
    expect(picture(tester).colorFilter, ColorFilter.mode(tone, BlendMode.srcIn));
  });

  for (final brightness in Brightness.values) {
    testWidgets('a flat icon is visible on every tile in ${brightness.name} mode', (tester) async {
      for (final hex in {...categoryColors, ..._defaultCategoryColors, null}) {
        for (final MapEntry(key: name, value: ownColor) in _flatIcons().entries) {
          final avatar = CategoryAvatar(category: category(icon: name, color: hex));
          await pump(tester, avatar, brightness: brightness);
          expect(shownAsset(tester), _colorAsset(name));

          final pastel = tile(tester).color!;
          final icon = picture(tester).bytesLoader;
          final drawn = (await tester.runAsync(() => _drawnColors(icon)))!.first;

          final reason = '$name on $hex';
          expect(contrastRatio(drawn, pastel), greaterThanOrEqualTo(3), reason: reason);
          final isOwnColorVisible = contrastRatio(ownColor, pastel) >= 3;
          expect(drawn == ownColor, isOwnColorVisible, reason: reason);
        }
      }
    });

    testWidgets('an icon of several colors keeps them in ${brightness.name} mode', (tester) async {
      final names = _iconNamesIn('assets/icons/fluent').difference({
        ..._flatIcons().keys,
        if (brightness == Brightness.dark) ..._namesWithLineIconInDarkMode,
      });

      for (final name in names) {
        for (final hex in categoryColors) {
          final avatar = CategoryAvatar(category: category(icon: name, color: hex));
          await pump(tester, avatar, brightness: brightness);

          expect(picture(tester).bytesLoader, SvgAssetLoader(_colorAsset(name)), reason: name);
        }
      }
    });

    testWidgets('the sign in a recolored icon shows the tile in ${brightness.name} mode',
        (tester) async {
      await pump(
        tester,
        const CategoryIconTile(iconName: 'wifi', color: _orange),
        brightness: brightness,
      );
      final icon = picture(tester).bytesLoader;
      final drawn = (await tester.runAsync(() => _drawnColors(icon)))!;

      final pastel = categoryPastel(_orange, brightness);
      expect(
        drawn.take(2).map((color) => color.toARGB32()),
        [categoryTone(_orange, brightness).toARGB32(), pastel.toARGB32()],
      );
    });
  }

  testWidgets('a flat icon that is visible keeps its color and its white sign', (tester) async {
    const black = Color(0xFF000000);
    await pump(
      tester,
      const CategoryIconTile(iconName: 'wifi', color: black),
      brightness: Brightness.dark,
    );
    final icon = picture(tester).bytesLoader;
    final drawn = (await tester.runAsync(() => _drawnColors(icon)))!;

    expect(drawn.take(2), [_flatIcons()['wifi'], _white]);
  });

  testWidgets('an unknown, missing or uncategorized icon falls back to the shapes', (tester) async {
    for (final shown in [category(icon: 'no-such-icon'), category(), null]) {
      await pump(tester, CategoryAvatar(category: shown));
      expect(shownAsset(tester), _lineAsset('shapes'));
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('the tile has the pastel category color in ${brightness.name} mode', (tester) async {
      await pump(tester, CategoryAvatar(category: category(icon: 'pizza')), brightness: brightness);

      expect(tile(tester).color, categoryPastel(_orange, brightness));
    });

    testWidgets('uncategorized and transfers share the neutral tile in ${brightness.name} mode',
        (tester) async {
      await pump(tester, const CategoryAvatar(category: null), brightness: brightness);
      final uncategorized = tile(tester);
      await pump(tester, const TransferAvatar(), brightness: brightness);

      expect(tile(tester), uncategorized);
      // A translucent neutral would leave the icon hardly visible
      expect(uncategorized.color!.a, 1);
      expect(shownAsset(tester), _lineAsset('arrow-left-right'));
    });
  }

  testWidgets('size and corners grow together', (tester) async {
    await pump(tester, CategoryAvatar(category: category(icon: 'pizza'), size: 68));
    expect(tester.getSize(find.byType(CategoryAvatar)), const Size.square(68));
    expect(tile(tester).borderRadius, BorderRadius.circular(18));

    await pump(tester, CategoryAvatar(category: category(icon: 'pizza'), size: 34));
    expect(tester.getSize(find.byType(CategoryAvatar)), const Size.square(34));
    expect(tile(tester).borderRadius, BorderRadius.circular(9));
  });
}
