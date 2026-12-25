import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/guided_create_setting.dart';
import 'package:sure_mobile/services/preferences_service.dart';

void main() {
  bool isOn(WidgetTester tester) => tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  Future<void> restart(WidgetTester tester) async {
    PreferencesService.resetForTest();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GuidedCreateSetting())));
    await tester.pumpAndSettle();
  }

  testWidgets('is on until it is turned off, and stays off', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await restart(tester);
    expect(isOn(tester), isTrue);

    await tester.tap(find.text('Enter transactions step by step'));
    await tester.pumpAndSettle();
    expect(isOn(tester), isFalse);
    expect(await PreferencesService.instance.getGuidesNewTransactions(), isFalse);

    await restart(tester);
    expect(isOn(tester), isFalse);
  });
}
