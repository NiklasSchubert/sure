import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_form_screen.dart';
import 'package:sure_mobile/fork/category_icon_picker.dart';

/// The API does not list the colors and icons, so the app's copies are checked
/// against the server's source.
void main() {
  final serverModel = File('../app/models/category.rb').readAsStringSync();

  List<String> wordsIn(RegExp list) =>
      list.firstMatch(serverModel)!.group(1)!.trim().split(RegExp(r'\s+'));

  test('the colors are the palette of the web', () {
    expect(categoryColors, wordsIn(RegExp(r'COLORS = %w\[(.*?)\]')));
  });

  test('the icons are those the web offers', () {
    expect(categoryIcons, wordsIn(RegExp(r'def icon_codes\s+%w\[(.*?)\]', dotAll: true)));
  });

  test('the app can draw every icon', () {
    final missing =
        categoryIcons.where((name) => !File('assets/icons/lucide/$name.svg').existsSync());

    expect(missing, isEmpty);
  });
}
