import 'package:flutter/material.dart';

import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'account_statements_screen.dart';
import 'automatic_imports_screen.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'family_exports_screen.dart';
import 'list_page_parts.dart';
import 'strings/account_statement_strings.dart';
import 'strings/automatic_import_strings.dart';
import 'strings/family_export_strings.dart';
import 'strings/import_export_strings.dart';

class ImportExportScreen extends StatelessWidget {
  const ImportExportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = ImportExportStrings.of(context);
    final exportStrings = FamilyExportStrings.of(context);
    final statementStrings = AccountStatementStrings.of(context);
    final importStrings = AutomaticImportStrings.of(context);

    Widget row(IconData icon, String title, String subtitle, WidgetBuilder screen) {
      return ListTile(
        leading: RowIcon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, BankSyncScope.route<void>(context, screen)),
      );
    }

    return CollapsingPage(
      title: strings.title,
      slivers: [
        PageList(
          padding: const EdgeInsets.symmetric(vertical: SureSpacing.xl),
          children: [
            RowGroup(
              rows: [
                row(
                  Icons.file_download_outlined,
                  exportStrings.title,
                  exportStrings.subtitle,
                  (_) => const FamilyExportsScreen(),
                ),
                row(
                  Icons.description_outlined,
                  statementStrings.title,
                  statementStrings.subtitle,
                  (_) => const AccountStatementsScreen(),
                ),
                row(
                  Icons.upload_file,
                  importStrings.title,
                  importStrings.subtitle,
                  (_) => const AutomaticImportsScreen(),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.lg, SureSpacing.xl, 0),
              child: Text(
                strings.needsConnection,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: SureColors.of(context).palette.textSecondary),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
