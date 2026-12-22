import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_list_group.dart';
import '../fork/bank_sync_scope.dart';
import '../fork/strings/assistant_strings.dart';
import '../fork/strings/recurring_strings.dart';
import '../fork/recurring_screen.dart';
import 'calendar_screen.dart';
import 'cash_flow_screen.dart';

class MoreScreen extends StatelessWidget {
  // fork: opening the assistant needs the AI opt-in prompt that lives in the navigation
  final Future<void> Function()? onOpenAssistant;

  const MoreScreen({super.key, this.onOpenAssistant});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      // Setting an explicit ListView padding opts out of the scroll view's
      // automatic safe-area inset, so restore it with SafeArea (keeps the group
      // clear of the status bar / home indicator).
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SureListGroup(
              children: [
                if (onOpenAssistant case final openAssistant?)
                  SureListRow(
                    leading: _iconBadge(context, Icons.chat_bubble_outline),
                    title: l.navAssistant,
                    subtitle: AssistantStrings.of(context).moreSubtitle,
                    showChevron: true,
                    onTap: openAssistant,
                  ),
                SureListRow(
                  leading: _iconBadge(context, Icons.calendar_month),
                  title: l.moreCalendar,
                  subtitle: l.moreCalendarSubtitle,
                  showChevron: true,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const CalendarScreen(),
                      ),
                    );
                  },
                ),
                SureListRow(
                  leading: _iconBadge(context, Icons.insights),
                  title: l.moreCashFlow,
                  subtitle: l.moreCashFlowSubtitle,
                  showChevron: true,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const CashFlowScreen(),
                      ),
                    );
                  },
                ),
                SureListRow(
                  leading: _iconBadge(context, Icons.event_repeat),
                  title: RecurringStrings.of(context).title,
                  subtitle: RecurringStrings.of(context).moreSubtitle,
                  showChevron: true,
                  onTap: () {
                    Navigator.push(
                      context,
                      BankSyncScope.route(
                        context,
                        (context) => const RecurringScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _iconBadge(BuildContext context, IconData icon) {
    final palette = SureColors.of(context).palette;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: palette.surfaceInset,
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
      ),
      child: Icon(icon, color: palette.textPrimary),
    );
  }
}
