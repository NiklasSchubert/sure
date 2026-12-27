import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'form_page.dart';
import 'managed_merchant.dart';
import 'merchant_logo.dart';
import 'merchant_picker_sheet.dart';
import 'merchant_rule.dart';
import 'recurring_form_fields.dart';
import 'snack_bars.dart';
import 'strings/merchant_rule_strings.dart';
import 'unsaved_edits_guard.dart';

/// Creates a rule, or edits [rule]. Pops with the saved rule.
class MerchantRuleFormScreen extends StatefulWidget {
  final MerchantRule? rule;

  /// Those a rule can lead to.
  final List<ManagedMerchant> merchants;

  /// May throw [ForkApiException], which the form shows.
  final Future<MerchantRule> Function(MerchantRuleDraft draft) onSave;

  const MerchantRuleFormScreen({
    super.key,
    this.rule,
    required this.merchants,
    required this.onSave,
  });

  @override
  State<MerchantRuleFormScreen> createState() => _MerchantRuleFormScreenState();
}

class _MerchantRuleFormScreenState extends State<MerchantRuleFormScreen> {
  static const _maxNameLength = 255;

  /// For a part of a name. A whole name may be shorter.
  static const _minPartLength = 2;

  final _formKey = GlobalKey<FormState>();
  final _merchantKey = GlobalKey();
  late final _nameController = TextEditingController(text: widget.rule?.name);
  late MerchantRuleKind _kind = widget.rule?.kind ?? MerchantRuleKind.contains;
  late ManagedMerchant? _merchant = widget.rule?.merchant;
  bool _isMerchantMissing = false;
  bool _isSaving = false;
  String? _error;

  bool get _hasUnsavedEdits =>
      !_isSaving &&
      (_nameController.text.trim() != (widget.rule?.name ?? '') ||
          _kind != (widget.rule?.kind ?? MerchantRuleKind.contains) ||
          _merchant?.id != widget.rule?.merchant.id);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickMerchant() async {
    final picked = await showMerchantPicker(context, merchants: () => widget.merchants);
    if (picked == null || !mounted) return;
    setState(() {
      _merchant = picked;
      _isMerchantMissing = false;
    });
  }

  String? _nameError(MerchantRuleStrings strings, String name) {
    if (name.isEmpty) return strings.nameMissing;
    final isPart = _kind != MerchantRuleKind.exact;
    return isPart && name.length < _minPartLength ? strings.nameTooShort : null;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final merchant = _merchant;
    setState(() => _isMerchantMissing = merchant == null);
    if (!validateInView(_formKey)) return;
    if (merchant == null) {
      return scrollToFirstError({
        _merchantKey: MerchantRuleStrings.of(context).merchantMissing,
      });
    }

    final strings = MerchantRuleStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    // Not once the user went back, even while the form still slides out
    bool isOpen() => mounted && (route?.isCurrent ?? false);

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave(
        (kind: _kind, name: _nameController.text.trim(), merchantId: merchant.id),
      );
      if (isOpen()) navigator.pop(saved);
    } on ForkApiException catch (e) {
      if (isOpen()) {
        setState(() => _error = strings.failure(e));
      } else {
        messenger.showError(strings.failure(e));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_nameController],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = MerchantRuleStrings.of(context);
    final merchant = _merchant;
    return Form(
      key: _formKey,
      child: FormPage(
        title: widget.rule == null ? strings.newRule : strings.editRule,
        isLocked: _isSaving,
        saveBar: RecurringSaveBar(error: _error, isSaving: _isSaving, onSave: _save),
        children: [
          RecurringSelect(
            label: strings.kindLabel,
            selected: _kind,
            options: {for (final kind in MerchantRuleKind.values) kind: strings.kind(kind)},
            onSelected: (kind) => setState(() => _kind = kind),
          ),
          const SizedBox(height: SureSpacing.xl),
          TextFormField(
            controller: _nameController,
            maxLength: _maxNameLength,
            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            decoration: InputDecoration(
              labelText: strings.name,
              helperText: strings.nameHint,
              helperMaxLines: 6,
            ),
            autocorrect: false,
            validator: (name) => _nameError(strings, (name ?? '').trim()),
          ),
          const SizedBox(height: SureSpacing.xl),
          RecurringTapField(
            key: _merchantKey,
            label: strings.merchant,
            text: merchant?.name ?? '',
            leading: merchant == null ? null : MerchantAvatar(merchant: merchant, size: 28),
            icon: Icons.arrow_drop_down,
            error: _isMerchantMissing ? strings.merchantMissing : null,
            onTap: _pickMerchant,
          ),
        ],
      ),
    );
  }
}
