import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_spacing.dart';
import 'strings/upstream_texts.dart';
import 'system_bar_inset.dart';

/// Stands in for the icon of the control whose action is running.
class BusySpinner extends StatelessWidget {
  final double size;
  final Color? color;

  const BusySpinner({super.key, this.size = 20, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: color,
        semanticsLabel: translated(context, 'loading'),
      ),
    );
  }
}

/// The text of a Material button, with a spinner while its action runs.
class BusyLabel extends StatelessWidget {
  final String text;
  final bool isBusy;

  const BusyLabel(this.text, {super.key, required this.isBusy});

  @override
  Widget build(BuildContext context) {
    if (!isBusy) return Text(text);
    // A busy button is disabled and fades its text, but not its spinners
    final color =
        ProgressIndicatorTheme.of(context).color ?? DefaultTextStyle.of(context).style.color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BusySpinner(size: 16, color: color),
        const SizedBox(width: SureSpacing.md),
        Flexible(child: Text(text, style: TextStyle(color: color))),
      ],
    );
  }
}

/// The title of a switch that saves at once, with a spinner beside the switch
/// until it is saved.
class BusySwitchTitle extends StatelessWidget {
  final String text;
  final bool isBusy;

  const BusySwitchTitle(this.text, {super.key, required this.isBusy});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(text)),
        if (isBusy) const BusySpinner(size: 16),
      ],
    );
  }
}

/// Runs [action] for a control, one at a time. [builder] gets null instead of
/// the tap handler while it runs.
class BusyAction extends StatefulWidget {
  final Future<void> Function() action;
  final Widget Function(BuildContext context, VoidCallback? run) builder;

  const BusyAction({super.key, required this.action, required this.builder});

  @override
  State<BusyAction> createState() => _BusyActionState();
}

class _BusyActionState extends State<BusyAction> {
  bool _isRunning = false;

  Future<void> _run() async {
    if (_isRunning) return;
    setState(() => _isRunning = true);
    try {
      await widget.action();
    } finally {
      if (mounted) setState(() => _isRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _isRunning ? null : _run);
}

/// Tells [onWorkingChanged] when [work] begins and ends.
Future<T> tellingWork<T>(
  ValueChanged<bool>? onWorkingChanged,
  Future<T> Function() work,
) async {
  onWorkingChanged?.call(true);
  try {
    return await work();
  } finally {
    onWorkingChanged?.call(false);
  }
}

/// Loads again what could not be loaded.
class RetryButton extends StatelessWidget {
  final Future<void> Function() onRetry;

  const RetryButton({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return BusyAction(
      action: onRetry,
      builder: (context, retry) => OutlinedButton(
        onPressed: retry,
        child: BusyLabel(AppLocalizations.of(context).commonTryAgain, isBusy: retry == null),
      ),
    );
  }
}

/// Takes the place of what could not be loaded.
class LoadFailedView extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const LoadFailedView({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SureSpacing.huge).aboveSystemBar(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: SureSpacing.xl),
            RetryButton(onRetry: onRetry),
          ],
        ),
      ),
    );
  }
}

/// How many transactions a deletion affects, as far as the server says.
class AffectedTransactions extends StatelessWidget {
  final Future<int?> count;
  final String Function(int count) textOf;
  final String unknownText;

  const AffectedTransactions({
    super.key,
    required this.count,
    required this.textOf,
    required this.unknownText,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int?>(
      future: count,
      builder: (_, snapshot) {
        final isLoading = snapshot.connectionState != ConnectionState.done;
        if (isLoading) return const BusySpinner(size: 16);
        final counted = snapshot.data;
        return Text(counted == null ? unknownText : textOf(counted));
      },
    );
  }
}
