import 'package:flutter/material.dart';

import '../models/budget.dart';
import 'api/fork_api_client.dart';
import 'budget_failure.dart';
import 'budget_rollover_service.dart';
import 'busy.dart';
import 'strings/budget_strings.dart';

/// What came of switching. [isOutdated] when the amounts shown may be.
typedef _SwitchOutcome = ({String? failure, bool isOutdated});

/// Switches the rollover of [budgetCategory] and saves it at once.
class BudgetRolloverSwitch extends StatefulWidget {
  final BudgetCategory budgetCategory;
  final Future<String?> Function() accessToken;

  /// Called whenever the amounts shown may be out of date, even after this
  /// widget is gone.
  final VoidCallback onChanged;
  final BudgetRolloverService? service;

  const BudgetRolloverSwitch({
    super.key,
    required this.budgetCategory,
    required this.accessToken,
    required this.onChanged,
    this.service,
  });

  @override
  State<BudgetRolloverSwitch> createState() => _BudgetRolloverSwitchState();
}

class _BudgetRolloverSwitchState extends State<BudgetRolloverSwitch> {
  late final BudgetRolloverService _service = widget.service ?? BudgetRolloverService();
  late bool _isEnabled = widget.budgetCategory.rolloverEnabled;
  bool _isSaving = false;
  String? _failure;

  Future<void> _switch(bool enabled) async {
    if (_isSaving) return;

    final strings = BudgetStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final route = ModalRoute.of(context);
    setState(() {
      _isEnabled = enabled;
      _isSaving = true;
      _failure = null;
    });
    final outcome = await _save(enabled, strings);
    if (outcome.isOutdated) widget.onChanged();

    // A dismissed sheet stays mounted while it slides away
    final isOpen = route?.isCurrent ?? false;
    final failure = outcome.failure;
    if (isOpen) {
      setState(() {
        // After an unclear answer, switching again repeats the same request
        _isEnabled = failure == null ? enabled : !enabled;
        _isSaving = false;
        _failure = failure;
      });
      return;
    }

    if (failure != null) messenger.showSnackBar(SnackBar(content: Text(failure)));
  }

  Future<_SwitchOutcome> _save(bool enabled, BudgetStrings strings) async {
    final token = await widget.accessToken();
    if (token == null) return (failure: strings.signInAgain, isOutdated: false);

    try {
      await _service.setEnabled(
        enabled,
        accessToken: token,
        budgetCategoryId: widget.budgetCategory.id,
      );
      return (failure: null, isOutdated: true);
    } on ForkApiException catch (e) {
      if (e.mayHaveChangedBudget) return (failure: strings.rolloverUnclear, isOutdated: true);
      final failure = budgetFailureMessage(
        e,
        strings,
        unsupported: strings.rolloverUnsupported,
        fallback: strings.rolloverFailed,
      );
      return (failure: failure, isOutdated: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = BudgetStrings.of(context);
    final failure = _failure;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: BusySwitchTitle(strings.rollover, isBusy: _isSaving),
          subtitle: Text(
            [
              strings.rolloverExplanation,
              if (widget.budgetCategory.inheritsParentBudget) strings.rolloverWhileShared,
            ].join(' '),
          ),
          value: _isEnabled,
          onChanged: _isSaving ? null : _switch,
        ),
        if (failure != null)
          Text(failure, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}
