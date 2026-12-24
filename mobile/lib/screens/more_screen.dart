import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../widgets/sure_list_group.dart';
import '../fork/collapsing_page.dart';
import '../fork/more_entries.dart';
import '../fork/sync_banner.dart';
import '../fork/tab_actions.dart';
import 'calendar_screen.dart';
import 'cash_flow_screen.dart';

class MoreScreen extends StatelessWidget {
  // fork: opening the assistant needs the AI opt-in prompt that lives in the navigation
  final Future<void> Function()? onOpenAssistant;

  const MoreScreen({super.key, this.onOpenAssistant});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return CollapsingPage(
      title: l.navMore,
      actions: const [TabActions()],
      belowHeader: const SyncBanner(),
      slivers: [
        PageList(
          padding: const EdgeInsets.all(16),
          children: [
            SureListGroup(
              children: [
                if (onOpenAssistant case final openAssistant?)
                  assistantMoreRow(context, _iconBadge, openAssistant),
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
                ...forkMoreRows(context, _iconBadge),
              ],
            ),
          ],
        ),
      ],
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
