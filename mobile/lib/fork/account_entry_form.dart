import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'recurring_form_fields.dart';
import 'snack_bars.dart';
import 'strings/account_entry_strings.dart';

enum EntryAction { save, delete }

/// Saving and deleting for the forms of an account's entries. The user may leave
/// while a request runs: its outcome is still told, and [onChanged] called.
mixin AccountEntryForm<W extends StatefulWidget> on State<W> {
  EntryAction? _running;
  bool _isAsking = false;
  String? _error;

  bool get isBusy => _running != null;

  /// Whether the button for [action] shows that it runs.
  bool shows(EntryAction action) => _running == action && !_isAsking;

  String? get formError => _error;

  /// Has no button pretend to work while the user is asked something.
  Future<T> whileAsking<T>(Future<T> Function() ask) async {
    setState(() => _isAsking = true);
    try {
      return await ask();
    } finally {
      if (mounted) setState(() => _isAsking = false);
    }
  }

  /// Runs [write], which completes with what to tell the user, or with null
  /// when they backed out. [onUncertain] gets the token once the entry may have
  /// changed without the server saying how.
  Future<void> submit(
    AccountEntryStrings strings,
    Future<String?> Function(String accessToken) write, {
    required EntryAction action,
    required void Function(String accessToken) onUncertain,
  }) async {
    if (isBusy) return;
    final auth = context.read<AuthProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    // Not once the user went back, even while the form still slides out
    bool isOpen() => mounted && (route?.isCurrent ?? false);
    void say(String message) => messenger.showSnackBar(SnackBar(content: Text(message)));
    void complain(String message) =>
        isOpen() ? setState(() => _error = message) : messenger.showError(message);

    setState(() {
      _running = action;
      _error = null;
    });
    try {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) {
        complain(strings.signInAgain);
        return;
      }
      try {
        final outcome = await write(accessToken);
        if (outcome == null) return;
        say(outcome);
        if (isOpen()) navigator.pop();
      } on UnconfirmedWriteException {
        onUncertain(accessToken);
        messenger.showError(strings.unconfirmed);
        if (isOpen()) navigator.pop();
      } on ForkApiException catch (e) {
        if (AccountEntryStrings.isGone(e)) onUncertain(accessToken);
        complain(strings.failure(e));
      }
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }
}

/// Below the fields of an entry's form.
class EntrySaveBar extends StatelessWidget {
  final AccountEntryForm form;
  final VoidCallback onSave;

  const EntrySaveBar({super.key, required this.form, required this.onSave});

  @override
  Widget build(BuildContext context) => RecurringSaveBar(
        error: form.formError,
        isSaving: form.shows(EntryAction.save),
        onSave: form.isBusy ? null : onSave,
      );
}

/// After the fields of an existing entry.
class EntryDeleteButton extends StatelessWidget {
  final AccountEntryForm form;
  final VoidCallback onDelete;

  const EntryDeleteButton({super.key, required this.form, required this.onDelete});

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: form.isBusy ? null : onDelete,
        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
        child: BusyLabel(
          AppLocalizations.of(context).commonDelete,
          isBusy: form.shows(EntryAction.delete),
        ),
      );
}

/// Why [text] cannot be saved in a column with [decimals] after and [digits]
/// before the point, or null when it can.
String? decimalProblem(
  String text,
  AccountEntryStrings strings, {
  required int decimals,
  required int digits,
  bool mayBeNegative = false,
  bool mayBeZero = true,
}) {
  final decimal = parseDecimalInput(text);
  if (decimal == null) return strings.numberInvalid;
  if (isNegativeDecimal(decimal) && !mayBeNegative) {
    return mayBeZero ? strings.mustNotBeNegative : strings.mustBePositive;
  }
  if (isZeroDecimal(decimal) && !mayBeZero) return strings.mustBePositive;
  if (decimalPlaces(decimal) > decimals) return strings.tooManyDecimals(decimals);
  return wholeDigits(decimal) > digits ? strings.numberTooLarge : null;
}

class DecimalField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String> validator;
  final bool enabled;
  final bool mayBeNegative;
  final String? suffix;

  const DecimalField({
    super.key,
    required this.controller,
    required this.label,
    required this.validator,
    this.enabled = true,
    this.mayBeNegative = false,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        enabled: enabled,
        keyboardType: TextInputType.numberWithOptions(decimal: true, signed: mayBeNegative),
        decoration: InputDecoration(labelText: label, suffixText: suffix),
        validator: enabled ? validator : null,
      ),
    );
  }
}

class EntryDateField extends StatelessWidget {
  // The server takes entries of the last 30 years
  static const _earliestYearsAgo = 30;

  final String label;
  final DateTime date;
  final DateTime lastDate;
  final bool enabled;
  final ValueChanged<DateTime> onPicked;

  const EntryDateField({
    super.key,
    required this.label,
    required this.date,
    required this.lastDate,
    required this.onPicked,
    this.enabled = true,
  });

  Future<void> _pick(BuildContext context) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final earliest = DateTime(today.year - _earliestYearsAgo, today.month, today.day + 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: date.isBefore(earliest) ? date : earliest,
      lastDate: date.isAfter(lastDate) ? date : lastDate,
    );
    if (picked != null && context.mounted) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: IgnorePointer(
        ignoring: !enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: RecurringTapField(
            label: label,
            text: DateFormat.yMMMd(deviceLocale).format(date),
            icon: Icons.calendar_today,
            onTap: () => _pick(context),
          ),
        ),
      ),
    );
  }
}

/// Asks before an entry is deleted, naming it in [details].
Future<bool> confirmEntryDeletion(
  BuildContext context, {
  required String question,
  required List<String> details,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      return AlertDialog(
        title: Text(question),
        content: Text(details.join('\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(l.commonDelete),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
