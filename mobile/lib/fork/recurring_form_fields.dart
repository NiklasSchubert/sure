import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_colors.dart';
import 'device_locale.dart';
import 'strings/recurring_strings.dart';

/// Offered below the currencies the user already has. The server replaces a
/// currency it does not know without saying so, so all of these are known.
const recurringCurrencies = [
  'EUR', 'USD', 'GBP', 'CHF', 'JPY', 'CAD', 'AUD', 'NZD', 'SEK', 'NOK', 'DKK', 'ISK', //
  'PLN', 'CZK', 'HUF', 'RON', 'BGN', 'TRY', 'UAH', 'ILS', 'AED', 'SAR', 'ZAR', 'EGP', //
  'NGN', 'KES', 'INR', 'PKR', 'BDT', 'LKR', 'CNY', 'HKD', 'TWD', 'KRW', 'SGD', 'MYR', //
  'THB', 'IDR', 'PHP', 'VND', 'BRL', 'MXN', 'ARS', 'CLP', 'COP', 'PEN',
];

class RecurringSelect<T> extends StatelessWidget {
  final String label;
  final T selected;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;
  final String? error;

  const RecurringSelect({
    super.key,
    required this.label,
    required this.selected,
    required this.options,
    required this.onSelected,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label, errorText: error),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: selected,
          isExpanded: true,
          isDense: true,
          style: Theme.of(context).textTheme.bodyLarge,
          items: [
            for (final MapEntry(key: option, value: name) in options.entries)
              DropdownMenuItem<T>(
                value: option,
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          // T itself may be nullable, so null can be a choice here
          onChanged: (option) => onSelected(option as T),
        ),
      ),
    );
  }
}

class RecurringTapField extends StatelessWidget {
  final String label;
  final String text;

  /// Beside the label, for forms whose other fields have one there.
  final IconData? leadingIcon;
  final IconData? icon;
  final VoidCallback onTap;
  final Widget? trailing;
  final String? error;

  const RecurringTapField({
    super.key,
    required this.label,
    required this.text,
    this.leadingIcon,
    this.icon,
    required this.onTap,
    this.trailing,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          errorText: error,
          prefixIcon: leadingIcon == null ? null : Icon(leadingIcon),
          suffixIcon: trailing ?? (icon == null ? null : Icon(icon)),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }
}

class RecurringDateField extends StatelessWidget {
  static final _firstDate = DateTime(1990);
  static final _lastDate = DateTime(2100);

  final String label;
  final DateTime? date;
  final ValueChanged<DateTime> onPicked;

  /// Null when the date is required.
  final VoidCallback? onCleared;

  const RecurringDateField({
    super.key,
    required this.label,
    required this.date,
    required this.onPicked,
    this.onCleared,
  });

  Future<void> _pick(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _pickable(date ?? DateTime.now()),
      firstDate: _firstDate,
      lastDate: _lastDate,
    );
    if (picked != null && context.mounted) onPicked(picked);
  }

  static DateTime _pickable(DateTime date) {
    if (date.isBefore(_firstDate)) return _firstDate;
    return date.isAfter(_lastDate) ? _lastDate : date;
  }

  @override
  Widget build(BuildContext context) {
    final strings = RecurringStrings.of(context);
    final shownDate = date;
    final canClear = shownDate != null && onCleared != null;

    return RecurringTapField(
      label: label,
      text: shownDate == null ? strings.noDate : DateFormat.yMMMd(deviceLocale).format(shownDate),
      icon: Icons.calendar_today,
      onTap: () => _pick(context),
      trailing: canClear
          ? IconButton(
              icon: const Icon(Icons.clear),
              tooltip: strings.clearDate,
              onPressed: onCleared,
            )
          : null,
    );
  }
}

class RecurringHint extends StatelessWidget {
  final String text;

  const RecurringHint(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    return Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
    );
  }
}

class RecurringLoadError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const RecurringLoadError({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(message, textAlign: TextAlign.center),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(AppLocalizations.of(context).commonTryAgain),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stays below the scrolling form, so that what went wrong is always in view.
class RecurringSaveBar extends StatelessWidget {
  final String? error;
  final bool isSaving;
  final VoidCallback onSave;

  const RecurringSaveBar({
    super.key,
    required this.error,
    required this.isSaving,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final errorText = error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (errorText != null)
            Semantics(
              liveRegion: true,
              child: Text(
                errorText,
                style: TextStyle(color: SureColors.of(context).palette.destructive),
              ),
            ),
          FilledButton(
            onPressed: isSaving ? null : onSave,
            child: isSaving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(AppLocalizations.of(context).commonSave),
          ),
        ],
      ),
    );
  }
}
