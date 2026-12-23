import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/theme/sure_tokens.dart';
import 'package:sure_mobile/widgets/sure_text_field.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = Brightness.light,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        theme:
            brightness == Brightness.light ? SureTheme.light : SureTheme.dark,
        home: Scaffold(body: child),
      ),
    );
  }

  InputDecoration decorationOf(WidgetTester tester) => tester
      .widget<InputDecorator>(find.byType(InputDecorator))
      .decoration;

  Color? labelColorOf(WidgetTester tester) => tester
      .renderObject<RenderParagraph>(find.text('Email'))
      .text
      .style
      ?.color;

  Color sideColorOf(InputBorder? b) =>
      (b as OutlineInputBorder).borderSide.color;

  // Brightness-aware by contract — the field builds its chrome from the palette,
  // so assert it resolves the right tokens in both themes.
  for (final (brightness, tokens) in [
    (Brightness.light, SureTokens.light),
    (Brightness.dark, SureTokens.dark),
  ]) {
    testWidgets('builds the field chrome from tokens (${brightness.name})', (
      tester,
    ) async {
      await pump(
        tester,
        const SureTextField(hint: 'Search'),
        brightness: brightness,
      );

      final deco = decorationOf(tester);
      expect(deco.filled, isTrue);
      expect(deco.fillColor, tokens.container);
      expect(sideColorOf(deco.enabledBorder), tokens.borderSecondary);
      expect(sideColorOf(deco.focusedBorder), tokens.borderPrimary);
      expect(sideColorOf(deco.errorBorder), tokens.destructive);
      expect(sideColorOf(deco.disabledBorder), tokens.borderSubdued);
      expect(
        (deco.enabledBorder as OutlineInputBorder).borderRadius,
        BorderRadius.circular(SureTokens.radiusLg),
      );
      expect(deco.hintStyle?.color, tokens.textSubdued);
      expect(deco.errorStyle?.color, tokens.destructive);
    });
  }

  testWidgets('labels the field like every other field of the app', (
    tester,
  ) async {
    await pump(tester, const SureTextField(label: 'Email', hint: 'you@x.com'));
    expect(find.text('Email'), findsOneWidget);
    expect(decorationOf(tester).labelText, 'Email');
  });

  testWidgets('the label names the field for screen readers',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, const SureTextField(label: 'Email'));
    expect(find.bySemanticsLabel('Email'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('label uses secondary when enabled, subdued when disabled',
      (tester) async {
    await pump(tester, const SureTextField(label: 'Email'));
    expect(labelColorOf(tester), SureTokens.light.textSecondary);

    await pump(tester, const SureTextField(label: 'Email', enabled: false));
    await tester.pumpAndSettle();
    expect(labelColorOf(tester), SureTokens.light.textSubdued);
  });

  testWidgets('minLines alone does not trip the maxLines assert',
      (tester) async {
    // maxLines defaults to 1; a caller passing only minLines must not crash.
    await pump(tester, const SureTextField(minLines: 3));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, 3);
    expect(field.maxLines, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('obscureText is forwarded and forces a single line', (
    tester,
  ) async {
    await pump(tester, const SureTextField(obscureText: true, maxLines: 4));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.obscureText, isTrue);
    expect(field.maxLines, 1);
  });

  testWidgets('validator surfaces the error in the destructive token', (
    tester,
  ) async {
    final key = GlobalKey<FormState>();
    await pump(
      tester,
      Form(
        key: key,
        child: const SureTextField(label: 'Name', validator: _required),
      ),
    );
    key.currentState!.validate();
    await tester.pump();
    expect(find.text('Required'), findsOneWidget);
    final error = tester.widget<Text>(find.text('Required'));
    expect(error.style?.color, SureTokens.light.destructive);
  });
}

String? _required(String? v) => (v == null || v.isEmpty) ? 'Required' : null;
