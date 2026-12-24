import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_button.dart';

import '../support/contrast.dart';
import '../support/sure_palette.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

typedef _Look = ({Color? fill, Color? text, double? textSize, FontWeight? weight, Object? corners});

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester, ThemeData theme, Widget child) {
    usePhone(tester);
    return tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: Center(child: child))));
  }

  TextStyle textStyleOf(WidgetTester tester, Finder button) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: button, matching: find.byType(RichText)).last,
      )
      .text
      .style!;

  _Look lookOf(WidgetTester tester, Finder button) {
    final material = tester.widget<Material>(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );
    final text = textStyleOf(tester, button);
    return (
      fill: material.color,
      text: text.color,
      textSize: text.fontSize,
      weight: text.fontWeight,
      corners: (material.shape! as RoundedRectangleBorder).borderRadius,
    );
  }

  _Look sureLookOf(WidgetTester tester) {
    final button = find.byType(SureButton);
    final box = tester
        .widget<AnimatedContainer>(
          find.descendant(of: button, matching: find.byType(AnimatedContainer)),
        )
        .decoration! as BoxDecoration;
    final text = textStyleOf(tester, button);
    return (
      fill: box.color,
      text: text.color,
      textSize: text.fontSize,
      weight: text.fontWeight,
      corners: box.borderRadius,
    );
  }

  for (final (brightness, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    for (final (name, button, variant) in <(String, Widget, SureButtonVariant)>[
      (
        'filled',
        FilledButton(onPressed: () {}, child: const Text('Save')),
        SureButtonVariant.primary,
      ),
      (
        'elevated',
        ElevatedButton(onPressed: () {}, child: const Text('Save')),
        SureButtonVariant.primary,
      ),
      (
        'outlined',
        OutlinedButton(onPressed: () {}, child: const Text('Save')),
        SureButtonVariant.outline,
      ),
    ]) {
      testWidgets('an $name button looks like Sure\'s $variant ($brightness)', (tester) async {
        final sure = SureButton(label: 'Save', variant: variant, onPressed: () {});
        await pump(tester, theme, Column(children: [button, sure]));

        final look = lookOf(tester, find.byType(button.runtimeType));
        final sureLook = sureLookOf(tester);
        expect(look, (
          // Two ways to write fully transparent
          fill: sureLook.fill!.a == 0 ? Colors.transparent : sureLook.fill,
          text: sureLook.text,
          textSize: sureLook.textSize,
          weight: sureLook.weight,
          corners: sureLook.corners,
        ));
      });
    }
  }

  testWidgets('a disabled button has Material\'s disabled colors', (tester) async {
    await pump(
      tester,
      SureTheme.light,
      const FilledButton(onPressed: null, child: Text('Save')),
    );

    final look = lookOf(tester, find.byType(FilledButton));
    final onSurface = SureTheme.light.colorScheme.onSurface;
    expect(look.fill, onSurface.withValues(alpha: 0.12));
    expect(look.text, onSurface.withValues(alpha: 0.38));
  });

  testWidgets('buttons side by side share a height and the width', (tester) async {
    await pump(
      tester,
      SureTheme.light,
      Row(
        children: [
          Expanded(child: OutlinedButton(onPressed: () {}, child: const Text('Discard'))),
          const SizedBox(width: 16),
          Expanded(child: FilledButton(onPressed: () {}, child: const Text('Import'))),
        ],
      ),
    );

    final discard = tester.getSize(find.byType(OutlinedButton));
    expect(tester.getSize(find.byType(FilledButton)), discard);
    expect(discard.height, 48);
  });

  testWidgets('the buttons of a dialog stay beside each other', (tester) async {
    await pump(
      tester,
      SureTheme.light,
      AlertDialog(
        title: const Text('Delete?'),
        actions: [
          TextButton(onPressed: () {}, child: const Text('Cancel')),
          FilledButton(onPressed: () {}, child: const Text('Delete')),
        ],
      ),
    );

    final cancel = tester.getRect(find.byType(TextButton));
    final delete = tester.getRect(find.byType(FilledButton));
    expect(delete.left, greaterThan(cancel.right));
    expect(delete.center.dy, cancel.center.dy);
    expect(delete.width, lessThan(120));
  });

  for (final (brightness, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    for (final button in const <ButtonStyleButton>[
      FilledButton(onPressed: null, child: BusyLabel('Save', isBusy: true)),
      OutlinedButton(onPressed: null, child: BusyLabel('Save', isBusy: true)),
      TextButton(onPressed: null, child: BusyLabel('Save', isBusy: true)),
    ]) {
      testWidgets('a ${button.runtimeType} stays readable while it saves ($brightness)',
          (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: button),
          ),
        );

        final look = lookOf(tester, find.byType(button.runtimeType));
        final fill = Color.alphaBlend(look.fill!, theme.colorScheme.surface);
        final spinner =
            tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
        expect(contrast(look.text!, fill), greaterThanOrEqualTo(4.5));
        expect(contrast(spinner.color!, fill), greaterThanOrEqualTo(4.5));
      });
    }
  }

  testWidgets('a spinner alone takes the color of the text in its button', (tester) async {
    Color? spinnerColor() => ProgressIndicatorTheme.of(
          tester.element(find.byType(CircularProgressIndicator)),
        ).color;
    const spinner = CircularProgressIndicator();

    await pump(tester, SureTheme.light, FilledButton(onPressed: () {}, child: spinner));
    expect(spinnerColor(), lightPalette.textInverse);

    await pump(tester, SureTheme.light, const FilledButton(onPressed: null, child: spinner));
    expect(spinnerColor(), lightPalette.textPrimary);
  });
}
