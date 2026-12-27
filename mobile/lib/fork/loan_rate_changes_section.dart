import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'account_entry_form.dart';
import 'account_form_draft.dart';
import 'recurring_form_fields.dart';
import 'strings/managed_account_strings.dart';

/// The rates of a loan from a day on, one below the other.
class LoanRateChangesSection extends StatelessWidget {
  static const _decimals = 4;
  static const _digits = 3;

  final List<RateChangeDraft> rateChanges;

  /// Called after one was added, removed or got another date.
  final VoidCallback onChanged;

  const LoanRateChangesSection({
    super.key,
    required this.rateChanges,
    required this.onChanged,
  });

  void _add() {
    rateChanges.add(RateChangeDraft());
    onChanged();
  }

  void _remove(RateChangeDraft change) {
    rateChanges.remove(change);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(strings.rateChanges, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: SureSpacing.xs),
        RecurringHint(rateChanges.isEmpty ? strings.noRateChanges : strings.rateChangesHint),
        const SizedBox(height: SureSpacing.lg),
        for (final change in rateChanges) _buildRow(change, strings),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: Text(strings.addRateChange),
          ),
        ),
        const SizedBox(height: SureSpacing.lg),
      ],
    );
  }

  Widget _buildRow(RateChangeDraft change, ManagedAccountStrings strings) {
    return Row(
      key: change.key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            children: [
              FormField<DateTime>(
                validator: (_) => change.effectiveDate == null ? strings.required : null,
                builder: (state) => RecurringDateField(
                  label: strings.effectiveDate,
                  date: change.effectiveDate,
                  firstDate: DateTime(1950),
                  error: state.errorText,
                  onPicked: (date) {
                    change.effectiveDate = date;
                    onChanged();
                    if (state.hasError) state.validate();
                  },
                ),
              ),
              const SizedBox(height: SureSpacing.lg),
              DecimalField(
                controller: change.rate,
                label: strings.interestRate,
                suffix: '%',
                validator: (text) =>
                    decimalProblem(text ?? '', strings, decimals: _decimals, digits: _digits),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: strings.removeRateChange,
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _remove(change),
        ),
      ],
    );
  }
}
