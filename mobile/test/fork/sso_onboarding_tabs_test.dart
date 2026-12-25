import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/screens/sso_onboarding_screen.dart';

class _SsoAuthProvider extends ChangeNotifier implements AuthProvider {
  @override
  String? get ssoEmail => 'jane@example.com';
  @override
  String? get ssoFirstName => 'Jane';
  @override
  String? get ssoLastName => 'Doe';
  @override
  String? get errorMessage => null;
  @override
  bool get isLoading => false;
  @override
  bool get ssoAllowAccountCreation => true;
  @override
  bool get ssoHasPendingInvitation => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('each tab is one named button to a screen reader', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>(
        create: (_) => _SsoAuthProvider(),
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SsoOnboardingScreen(),
        ),
      ),
    );
    final l = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    SemanticsNode tab(String label) => tester.getSemantics(find.text(label).first);
    Matcher button(String label, {required bool isSelected}) => containsSemantics(
          label: label,
          isButton: true,
          isSelected: isSelected,
          hasTapAction: true,
        );

    expect(tab(l.ssoOnboardingTabLink), button(l.ssoOnboardingTabLink, isSelected: true));
    expect(tab(l.ssoOnboardingTabCreate), button(l.ssoOnboardingTabCreate, isSelected: false));

    await tester.tapAt(tester.getCenter(find.text(l.ssoOnboardingTabCreate).first));
    await tester.pumpAndSettle();
    expect(tab(l.ssoOnboardingTabCreate), button(l.ssoOnboardingTabCreate, isSelected: true));
  });
}
