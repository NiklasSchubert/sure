import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'insight.dart';
import 'insights_feed.dart';
import 'insights_screen.dart';
import 'strings/insight_strings.dart';

/// The most important insights, or nothing while there are none to show. The
/// dashboard rebuilds it with every reload of the accounts, which reloads it.
class InsightsDashboardCard extends StatefulWidget {
  final InsightsFeed? feed;

  const InsightsDashboardCard({super.key, this.feed});

  @override
  State<InsightsDashboardCard> createState() => _InsightsDashboardCardState();
}

class _InsightsDashboardCardState extends State<InsightsDashboardCard> {
  // Insight::FEED_LIMIT on the server
  static const _shownCount = 3;

  late final InsightsFeed _feed = widget.feed ?? InsightsFeed.instance;

  // Until then the list can be the previous user's
  late bool _isOpen;

  @override
  void initState() {
    super.initState();
    _isOpen = _feed.holdsListOf(InsightsFeed.ownerOf(context));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    await _feed.open(InsightsFeed.ownerOf(context));
    if (mounted) setState(() => _isOpen = true);
    final token = await auth.getValidAccessToken();
    if (token == null) return;

    try {
      await _feed.load(token);
    } on ForkApiException {
      // The Insights screen says what is wrong
    }
  }

  void _openInsights() {
    Navigator.push(context, BankSyncScope.route(context, (_) => InsightsScreen(feed: _feed)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = InsightStrings.of(context);
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final hidden = context.watch<PrivacyProvider>().hidden;

    return ListenableBuilder(
      listenable: _feed,
      builder: (context, _) {
        final insights = _feed.insights ?? const <Insight>[];
        if (!_isOpen || insights.isEmpty) return const SizedBox.shrink();

        return SureCard(
          margin: const EdgeInsets.fromLTRB(
            SureSpacing.xl,
            SureSpacing.xs,
            SureSpacing.xl,
            SureSpacing.md,
          ),
          onTap: _openInsights,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.title,
                style: textTheme.labelMedium?.copyWith(color: palette.textSecondary),
              ),
              for (final insight in insights.take(_shownCount))
                Padding(
                  padding: const EdgeInsets.only(top: SureSpacing.md),
                  child: Row(
                    children: [
                      Icon(insight.icon, size: 18, color: palette.textSecondary),
                      const SizedBox(width: SureSpacing.md),
                      Expanded(
                        child: Text(
                          maskInsightText(insight.title, hidden: hidden),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              if (insights.length > _shownCount)
                Padding(
                  padding: const EdgeInsets.only(top: SureSpacing.md),
                  child: Text(
                    strings.viewAll,
                    style: textTheme.bodySmall?.copyWith(color: palette.textSecondary),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
