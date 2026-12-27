import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'strings/import_setup_strings.dart';

/// What the pages of an import's setup share: where one is, and how to go on.
class SetupNavigation {
  final String title;

  /// From 0 to 1.
  final double progress;
  final bool isBusy;
  final VoidCallback onBack;
  final VoidCallback onLeave;

  /// Null while there is something left to do on the page.
  final VoidCallback? onNext;

  const SetupNavigation({
    required this.title,
    required this.progress,
    required this.isBusy,
    required this.onBack,
    required this.onLeave,
    required this.onNext,
  });
}

/// One page of an import's setup: a [question] and below it how to answer.
class ImportSetupPage extends StatelessWidget {
  final SetupNavigation navigation;
  final String question;
  final String? explanation;
  final RefreshCallback? onRefresh;
  final List<Widget> slivers;

  /// Beside the button that goes on.
  final Widget? secondaryAction;
  final String? nextLabel;

  const ImportSetupPage({
    super.key,
    required this.navigation,
    required this.question,
    this.explanation,
    this.onRefresh,
    required this.slivers,
    this.secondaryAction,
    this.nextLabel,
  });

  @override
  Widget build(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final explanation = this.explanation;
    return CollapsingPage(
      title: navigation.title,
      onBack: navigation.onBack,
      actions: [
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: strings.leave,
          onPressed: navigation.onLeave,
        ),
      ],
      belowHeader: LinearProgressIndicator(value: navigation.isBusy ? null : navigation.progress),
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            SureSpacing.xl,
            SureSpacing.xl,
            SureSpacing.xl,
            SureSpacing.md,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(header: true, child: Text(question, style: textTheme.titleLarge)),
                if (explanation != null) ...[
                  const SizedBox(height: SureSpacing.md),
                  Text(explanation),
                ],
              ],
            ),
          ),
        ),
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: SureSpacing.huge)),
      ],
      bottomBar: Padding(
        padding: const EdgeInsets.all(SureSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SureSpacing.md,
          children: [
            if (secondaryAction case final action?) action,
            FilledButton(
              onPressed: navigation.isBusy ? null : navigation.onNext,
              child: BusyLabel(nextLabel ?? strings.next, isBusy: navigation.isBusy),
            ),
          ],
        ),
      ),
    );
  }
}
