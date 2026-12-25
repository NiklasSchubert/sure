import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/models/category.dart' as models;

/// Creates [category] in the open category sheet. Only its name is typed, and
/// the server's answer decides about the parent.
Future<void> createCategoryInSheet(WidgetTester tester, models.Category category) async {
  final client = MockClient((request) async {
    final answer = request.method == 'POST'
        ? CategoryCache.toJson(category)
        : {'categories': <Object>[]};
    return http.Response(jsonEncode(answer), 200);
  });
  await http.runWithClient(() async {
    final newTile = find.byTooltip('New category');
    await tester.ensureVisible(newTile);
    await tester.tap(newTile);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, category.name);
    await tester.ensureVisible(find.text('Save').last);
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
  }, () => client);
}
