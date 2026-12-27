import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/sure_list_group.dart';
import 'bank_sync_scope.dart';
import 'bills_screen.dart';
import 'categories_screen.dart';
import 'import_export_screen.dart';
import 'insights_screen.dart';
import 'merchants_screen.dart';
import 'recurring_screen.dart';
import 'rules_screen.dart';
import 'spending_comparison_screen.dart';
import 'strings/assistant_strings.dart';
import 'strings/bills_strings.dart';
import 'strings/category_management_strings.dart';
import 'strings/import_export_strings.dart';
import 'strings/insight_strings.dart';
import 'strings/merchant_strings.dart';
import 'strings/recurring_strings.dart';
import 'strings/rule_strings.dart';
import 'strings/spending_comparison_strings.dart';
import 'strings/tag_strings.dart';
import 'strings/transfer_review_strings.dart';
import 'tags_screen.dart';
import 'transfer_review_screen.dart';

typedef IconBadgeBuilder = Widget Function(BuildContext context, IconData icon);

class _MoreEntry {
  final IconData icon;
  final String title;
  final String subtitle;
  final WidgetBuilder screen;

  const _MoreEntry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.screen,
  });
}

/// In the order More lists them, below upstream's own rows.
List<_MoreEntry> _entries(BuildContext context) => [
      _MoreEntry(
        icon: Icons.event_repeat,
        title: RecurringStrings.of(context).title,
        subtitle: RecurringStrings.of(context).moreSubtitle,
        screen: (_) => const RecurringScreen(),
      ),
      _MoreEntry(
        icon: Icons.receipt_long,
        title: BillsStrings.of(context).title,
        subtitle: BillsStrings.of(context).moreSubtitle,
        screen: (_) => const BillsScreen(),
      ),
      _MoreEntry(
        icon: Icons.category_outlined,
        title: CategoryManagementStrings.of(context).title,
        subtitle: CategoryManagementStrings.of(context).moreSubtitle,
        screen: (_) => const CategoriesScreen(),
      ),
      _MoreEntry(
        icon: Icons.sell_outlined,
        title: TagStrings.of(context).title,
        subtitle: TagStrings.of(context).moreSubtitle,
        screen: (_) => const TagsScreen(),
      ),
      _MoreEntry(
        icon: Icons.storefront_outlined,
        title: MerchantStrings.of(context).title,
        subtitle: MerchantStrings.of(context).moreSubtitle,
        screen: (_) => const MerchantsScreen(),
      ),
      _MoreEntry(
        icon: Icons.rule,
        title: RuleStrings.of(context).title,
        subtitle: RuleStrings.of(context).moreSubtitle,
        screen: (_) => const RulesScreen(),
      ),
      _MoreEntry(
        icon: Icons.swap_horiz,
        title: TransferReviewStrings.of(context).title,
        subtitle: TransferReviewStrings.of(context).moreSubtitle,
        screen: (_) => const TransferReviewScreen(),
      ),
      _MoreEntry(
        icon: Icons.lightbulb_outline,
        title: InsightStrings.of(context).title,
        subtitle: InsightStrings.of(context).moreSubtitle,
        screen: (_) => const InsightsScreen(),
      ),
      _MoreEntry(
        icon: Icons.compare_arrows,
        title: SpendingComparisonStrings.of(context).title,
        subtitle: SpendingComparisonStrings.of(context).moreSubtitle,
        screen: (_) => const SpendingComparisonScreen(),
      ),
      _MoreEntry(
        icon: Icons.import_export,
        title: ImportExportStrings.of(context).title,
        subtitle: ImportExportStrings.of(context).moreSubtitle,
        screen: (_) => const ImportExportScreen(),
      ),
    ];

List<Widget> forkMoreRows(BuildContext context, IconBadgeBuilder iconBadge) => [
      for (final entry in _entries(context))
        SureListRow(
          leading: iconBadge(context, entry.icon),
          title: entry.title,
          subtitle: entry.subtitle,
          showChevron: true,
          onTap: () => Navigator.push(context, BankSyncScope.route(context, entry.screen)),
        ),
    ];

Widget assistantMoreRow(
  BuildContext context,
  IconBadgeBuilder iconBadge,
  VoidCallback openAssistant,
) {
  return SureListRow(
    leading: iconBadge(context, Icons.chat_bubble_outline),
    title: AppLocalizations.of(context).navAssistant,
    subtitle: AssistantStrings.of(context).moreSubtitle,
    showChevron: true,
    onTap: openAssistant,
  );
}
