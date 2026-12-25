import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What is on the screen, at one pixel per logical pixel.
class ScreenPixels {
  final int width;
  final int height;
  final ByteData _rgba;

  const ScreenPixels._(this.width, this.height, this._rgba);

  static Future<ScreenPixels> read(WidgetTester tester) async {
    final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final pixels = await tester.runAsync(() async {
      final image = await layer.toImage(
        Offset.zero & tester.view.physicalSize,
        pixelRatio: 1 / tester.view.devicePixelRatio,
      );
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return rgba!;
    });
    return ScreenPixels._(size.width.toInt(), size.height.toInt(), pixels!);
  }

  int _at(int x, int y) => _rgba.getUint32((y * width + x) * 4);

  Color colorAt(Offset position) {
    final rgba = _at(position.dx.floor(), position.dy.floor());
    return Color((rgba & 0xFF) << 24 | rgba >> 8);
  }

  bool differsAt(ScreenPixels other, Offset position) =>
      _at(position.dx.floor(), position.dy.floor()) !=
      other._at(position.dx.floor(), position.dy.floor());

  /// Around all pixels that are not the same in [other], or null without any.
  Rect? differenceTo(ScreenPixels other) {
    Rect? difference;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (_at(x, y) == other._at(x, y)) continue;
        final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
        difference = difference?.expandToInclude(pixel) ?? pixel;
      }
    }
    return difference;
  }
}

/// Presses at [position] and expects ink that fills [shape] and nothing around it,
/// with corners that are left out when [isRounded].
Future<void> expectInk(
  WidgetTester tester, {
  required Offset position,
  required Rect shape,
  bool isRounded = true,
}) async {
  final resting = await ScreenPixels.read(tester);
  final gesture = await tester.startGesture(position);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 300));
  final pressed = await ScreenPixels.read(tester);
  await gesture.cancel();
  await tester.pumpAndSettle();

  final ink = pressed.differenceTo(resting);
  expect(ink, isNotNull, reason: 'No ink can be seen');
  expect(ink!.left, moreOrLessEquals(shape.left, epsilon: 1.01), reason: 'left of $ink');
  expect(ink.top, moreOrLessEquals(shape.top, epsilon: 1.01), reason: 'top of $ink');
  expect(ink.right, moreOrLessEquals(shape.right, epsilon: 1.01), reason: 'right of $ink');
  expect(ink.bottom, moreOrLessEquals(shape.bottom, epsilon: 1.01), reason: 'bottom of $ink');

  final inner = shape.deflate(1);
  for (final corner in [
    inner.topLeft,
    inner.topRight - const Offset(1, 0),
    inner.bottomLeft - const Offset(0, 1),
    inner.bottomRight - const Offset(1, 1),
  ]) {
    expect(pressed.differsAt(resting, corner), !isRounded, reason: 'corner at $corner');
  }
}
