import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'rule_service.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';

/// "12 changed", or why there is no such number.
String describeRunOutcome(RuleRun run, RuleStrings strings) {
  if (run.isPending) return strings.runPending;
  return run.hasFailed ? strings.runFailed : strings.runModified(run.modified);
}

String formatRunTime(DateTime time) => DateFormat.MMMd(deviceLocale).add_jm().format(time);

/// The latest runs of all rules.
class RuleRunsScreen extends StatefulWidget {
  final RuleService? service;
  final Future<String?> Function()? accessTokenLoader;

  const RuleRunsScreen({super.key, this.service, this.accessTokenLoader});

  @override
  State<RuleRunsScreen> createState() => _RuleRunsScreenState();
}

class _RuleRunsScreenState extends State<RuleRunsScreen> {
  late final RuleService _service = widget.service ?? RuleService();
  List<RuleRun>? _runs;
  ForkApiException? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    try {
      final token = await loader();
      if (token == null) throw const ForkApiException(401);
      final runs = await _service.fetchRuns(accessToken: token);
      if (!mounted) return;
      setState(() {
        _runs = runs.map(RuleRun.fromJson).toList();
        _failure = null;
      });
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _failure = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final runs = _runs;
    return CollapsingPage(
      title: strings.recentRuns,
      onRefresh: runs == null ? null : _load,
      slivers: runs == null
          ? [PageFill(child: _buildMissing(strings))]
          : _buildList(runs, strings),
    );
  }

  Widget _buildMissing(RuleStrings strings) {
    final failure = _failure;
    if (failure == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: failure.isNetworkError,
      message: strings.loadFailure(failure, strings.runsFailed),
      onRetry: _load,
    );
  }

  List<Widget> _buildList(List<RuleRun> runs, RuleStrings strings) {
    if (runs.isEmpty) {
      return [PageFill(child: PageMessage(icon: Icons.history, title: strings.noRuns))];
    }
    final failure = _failure;
    return [
      if (failure != null)
        SliverToBoxAdapter(
          child: PageNotice(
            icon: Icons.cloud_off,
            text: strings.loadFailure(failure, strings.runsFailed),
          ),
        ),
      RowSection.builder(
        rowCount: runs.length,
        rowBuilder: (_, index) => _RunRow(run: runs[index]),
      ),
      const PageEndGap(),
    ];
  }
}

class _RunRow extends StatelessWidget {
  final RuleRun run;

  const _RunRow({required this.run});

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final palette = SureColors.of(context).palette;
    final executedAt = run.executedAt;
    final error = run.error;
    final (icon, color) = switch (run) {
      _ when run.isPending => (Icons.hourglass_empty, palette.textSecondary),
      _ when run.hasFailed => (Icons.error_outline, palette.destructive),
      _ => (Icons.check_circle_outline, palette.success),
    };
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(run.ruleName ?? strings.unnamedRule),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (executedAt != null) formatRunTime(executedAt),
              strings.executionType(run.executionType),
            ].nonNulls.join(' · '),
          ),
          Text([strings.runProcessed(run.processed), describeRunOutcome(run, strings)].join(' · ')),
          if (error != null) Text(error, style: TextStyle(color: palette.destructive)),
        ],
      ),
    );
  }
}
