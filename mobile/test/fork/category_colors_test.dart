import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_colors.dart';
import 'package:sure_mobile/fork/category_form_screen.dart';

// The web also takes colors outside its palette
const _customColors = ['#000000', '#ffffff', '#ffff00', '#0000ff', '#737373'];

void main() {
  double contrast(Color a, Color b) {
    final luminances = [a.computeLuminance(), b.computeLuminance()]..sort();
    return (luminances.last + 0.05) / (luminances.first + 0.05);
  }

  for (final brightness in Brightness.values) {
    for (final hex in [...categoryColors, ..._customColors]) {
      test('the tone of $hex is readable on its pastel in ${brightness.name} mode', () {
        final color = parseHexColor(hex)!;

        final ratio = contrast(categoryTone(color, brightness), categoryPastel(color, brightness));

        expect(ratio, greaterThanOrEqualTo(4.5));
      });
    }
  }

  test('the pastel is the color under 55% white in light and 35% black in dark mode', () {
    const color = Color(0xFF6471EB);

    expect(categoryPastel(color, Brightness.light).toARGB32(), 0xFFB9BFF6);
    expect(categoryPastel(color, Brightness.dark).toARGB32(), 0xFF414999);
  });
}
