import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'app_look.dart';
import 'busy.dart';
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
    final field = InputDecorator(
      decoration: _fieldDecoration(
        context,
        label: label,
        hasError: error != null,
        suffixIcon: const Icon(Icons.arrow_drop_down),
      ),
      child: Text(
        options[selected] ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    );
    final button = DropdownButton<T>(
      value: selected,
      isExpanded: true,
      itemHeight: null,
      borderRadius: AppRadii.controlBorder,
      style: Theme.of(context).textTheme.bodyLarge,
      icon: const SizedBox.shrink(),
      // The field shows the choice
      selectedItemBuilder: (_) => [for (final _ in options.keys) const SizedBox.shrink()],
      items: [
        for (final MapEntry(key: option, value: name) in options.entries)
          DropdownMenuItem<T>(
            value: option,
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      // T itself may be nullable, so null can be a choice here
      onChanged: (option) => onSelected(option as T),
    );

    return _FieldSurface(
      error: error,
      child: MergeSemantics(
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            field,
            // All of the field can be tapped, and the menu is as wide
            Positioned.fill(
              child: ButtonTheme(
                alignedDropdown: true,
                child: DropdownButtonHideUnderline(child: button),
              ),
            ),
          ],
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

  /// In place of [leadingIcon], for a picture of the choice.
  final Widget? leading;
  final IconData? icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  final String? error;

  const RecurringTapField({
    super.key,
    required this.label,
    required this.text,
    this.leadingIcon,
    this.leading,
    this.icon,
    required this.onTap,
    this.trailing,
    this.error,
  });

  Widget? _prefix() {
    final leading = this.leading;
    if (leading == null) return leadingIcon == null ? null : Icon(leadingIcon);
    // Unlike an icon it would be stretched to the least size of a prefix
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.lg),
      child: Align(widthFactor: 1, heightFactor: 1, child: leading),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _FieldSurface(
      error: error,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.controlBorder,
        child: InputDecorator(
          decoration: _fieldDecoration(
            context,
            label: label,
            hasError: error != null,
            isEnabled: onTap != null,
            prefixIcon: _prefix(),
            suffixIcon: trailing ?? (icon == null ? null : Icon(icon)),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      ),
    );
  }
}

/// Draws the fill of a field behind the ink of [child], where an [InputDecorator]
/// would hide it, and [error] below, outside of the ink.
class _FieldSurface extends StatelessWidget {
  // As below a text field
  static const _errorGap = 4.0;

  final String? error;
  final Widget child;

  const _FieldSurface({required this.error, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fieldTheme = theme.inputDecorationTheme;
    final errorText = error;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: fieldTheme.fillColor,
          borderRadius: AppRadii.controlBorder,
          child: child,
        ),
        if (errorText != null)
          Semantics(
            container: true,
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(SureSpacing.lg, _errorGap, SureSpacing.lg, 0),
              child: Text(
                errorText,
                maxLines: fieldTheme.errorMaxLines,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.merge(fieldTheme.errorStyle),
              ),
            ),
          ),
      ],
    );
  }
}

/// For a field on a [_FieldSurface], which brings the fill and the error text.
InputDecoration _fieldDecoration(
  BuildContext context, {
  required String label,
  required bool hasError,
  bool isEnabled = true,
  Widget? prefixIcon,
  Widget? suffixIcon,
}) {
  final fieldTheme = Theme.of(context).inputDecorationTheme;
  return InputDecoration(
    filled: false,
    enabled: isEnabled,
    labelText: label,
    floatingLabelStyle: hasError ? fieldTheme.errorStyle : null,
    enabledBorder: hasError ? fieldTheme.errorBorder : null,
    disabledBorder: hasError ? fieldTheme.errorBorder : null,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
  );
}

class RecurringDateField extends StatelessWidget {
  final String label;
  final DateTime? date;

  /// 1990 when missing.
  final DateTime? firstDate;

  /// 2100 when missing.
  final DateTime? lastDate;
  final ValueChanged<DateTime> onPicked;

  /// Null when the date is required.
  final VoidCallback? onCleared;
  final String? error;

  /// Instead of "Not set", where no date means something else.
  final String? emptyText;

  const RecurringDateField({
    super.key,
    required this.label,
    required this.date,
    this.firstDate,
    this.lastDate,
    required this.onPicked,
    this.onCleared,
    this.error,
    this.emptyText,
  });

  Future<void> _pick(BuildContext context) async {
    final earliest = firstDate ?? DateTime(1990);
    final latest = lastDate ?? DateTime(2100);
    final picked = await showDatePicker(
      context: context,
      initialDate: _pickable(date ?? DateTime.now(), earliest, latest),
      firstDate: earliest,
      lastDate: latest,
    );
    if (picked != null && context.mounted) onPicked(picked);
  }

  static DateTime _pickable(DateTime date, DateTime earliest, DateTime latest) {
    if (date.isBefore(earliest)) return earliest;
    return date.isAfter(latest) ? latest : date;
  }

  @override
  Widget build(BuildContext context) {
    final strings = RecurringStrings.of(context);
    final shownDate = date;
    final canClear = shownDate != null && onCleared != null;
    final emptyText = this.emptyText ?? strings.noDate;

    return RecurringTapField(
      label: label,
      text: shownDate == null ? emptyText : DateFormat.yMMMd(deviceLocale).format(shownDate),
      icon: Icons.calendar_today,
      error: error,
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

/// Stays below the scrolling form, so that what went wrong is always in view.
class RecurringSaveBar extends StatelessWidget {
  /// "Save" unless given.
  final String? label;
  final String? error;
  final bool isSaving;
  final VoidCallback? onSave;

  const RecurringSaveBar({
    super.key,
    this.label,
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
            child: BusyLabel(label ?? AppLocalizations.of(context).commonSave, isBusy: isSaving),
          ),
        ],
      ),
    );
  }
}
