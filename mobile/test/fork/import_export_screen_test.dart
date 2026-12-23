import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_statements_screen.dart';
import 'package:sure_mobile/fork/family_exports_screen.dart';
import 'package:sure_mobile/fork/import_export_screen.dart';

import 'support/account_entries_harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (title, screen) in [
    ('Exports', FamilyExportsScreen),
    ('Statement vault', AccountStatementsScreen),
  ]) {
    testWidgets('leads to $title and says that it needs a connection', (tester) async {
      final server = AccountServer((_) => http.Response('', 500));
      await server.pump(tester, const ImportExportScreen());
      expect(find.textContaining('needs a connection'), findsOneWidget);

      await tester.tap(find.text(title));
      await tester.pumpAndSettle();

      expect(find.byType(screen), findsOneWidget);
    });
  }
}
