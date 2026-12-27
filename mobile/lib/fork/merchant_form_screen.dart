import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'api/fork_api_client.dart';
import 'color_choice_button.dart';
import 'form_page.dart';
import 'managed_merchant.dart';
import 'merchant_edit_service.dart';
import 'merchant_logo_edit.dart';
import 'phone_files.dart';
import 'recurring_form_fields.dart';
import 'strings/merchant_strings.dart';
import 'snack_bars.dart';
import 'unsaved_edits_guard.dart';

/// The palette the web offers.
const merchantColors = [
  '#e99537', '#4da568', '#6471eb', '#db5a54', '#df4e92',
  '#c44fe9', '#eb5429', '#61c9ea', '#805dee', '#6ad28a',
];

/// Creates a merchant, or edits [merchant]. The user may leave while it saves.
class MerchantFormScreen extends StatefulWidget {
  final ManagedMerchant? merchant;

  /// Completes with false when it was not saved and the user knows why. May
  /// throw [ForkApiException], which the form shows.
  final Future<bool> Function(MerchantDraft draft) onSave;

  final PhoneFiles files;

  const MerchantFormScreen({
    super.key,
    this.merchant,
    required this.onSave,
    this.files = const PhoneFiles(),
  });

  @override
  State<MerchantFormScreen> createState() => _MerchantFormScreenState();
}

class _MerchantFormScreenState extends State<MerchantFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.merchant?.name);
  late final _websiteController = TextEditingController(text: widget.merchant?.websiteUrl);
  late final List<String> _colors = _offeredColors();
  late final String? _initialColor = widget.merchant == null
      ? merchantColors[Random().nextInt(merchantColors.length)]
      : widget.merchant?.color;
  late String? _color = _initialColor;
  MerchantLogoEdit? _logoEdit;
  bool _isSaving = false;
  String? _error;

  bool get _hasUnsavedEdits =>
      !_isSaving &&
      (_nameController.text.trim() != (widget.merchant?.name ?? '') ||
          _websiteController.text.trim() != (widget.merchant?.websiteUrl ?? '') ||
          _color != _initialColor ||
          _logoEdit != null);

  @override
  void dispose() {
    _nameController.dispose();
    _websiteController.dispose();
    if (!_isSaving) _deletePickedLogo();
    super.dispose();
  }

  void _deletePickedLogo() {
    final edit = _logoEdit;
    if (edit is NewMerchantLogo) unawaited(widget.files.delete(edit.picked.file));
  }

  void _editLogo(MerchantLogoEdit? edit) {
    _deletePickedLogo();
    setState(() => _logoEdit = edit);
  }

  // Imports take colors outside the palette; keep the one it has
  List<String> _offeredColors() {
    final current = widget.merchant?.color;
    final isCustom = current != null && !merchantColors.contains(current.toLowerCase());
    return [if (isCustom) current, ...merchantColors];
  }

  Future<void> _save() async {
    if (_isSaving || !validateInView(_formKey)) return;

    final strings = MerchantStrings.of(context);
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
        MerchantDraft(
          name: _nameController.text.trim(),
          color: _color,
          websiteUrl: _websiteController.text.trim(),
          logo: _logoEdit,
        ),
      );
      if (saved && isOpen()) navigator.pop();
    } on ForkApiException catch (e) {
      if (isOpen()) {
        setState(() => _error = strings.failure(e));
      } else {
        messenger.showError(strings.failure(e));
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      } else {
        _deletePickedLogo();
      }
    }
  }

  Widget _buildLogo() {
    final merchant = widget.merchant;
    return ListenableBuilder(
      listenable: Listenable.merge([_nameController, _websiteController]),
      builder: (_, __) => MerchantLogoField(
        merchant: ManagedMerchant(
          id: merchant?.id ?? '',
          name: _nameController.text,
          color: _color,
          websiteUrl: _websiteController.text,
          logoUrl: merchant?.logoUrl,
          hasUploadedLogo: merchant?.hasUploadedLogo ?? false,
        ),
        edit: _logoEdit,
        canEdit: !(merchant?.isFromProvider ?? false),
        onEdited: _editLogo,
        files: widget.files,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_nameController, _websiteController],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = MerchantStrings.of(context);
    final theme = Theme.of(context);
    final merchant = widget.merchant;

    return Form(
      key: _formKey,
      child: FormPage(
        title: merchant == null ? strings.newMerchant : strings.editMerchant,
        isLocked: _isSaving,
        saveBar: RecurringSaveBar(error: _error, isSaving: _isSaving, onSave: _save),
        children: [
          Center(child: _buildLogo()),
          const SizedBox(height: 16),
          if (merchant != null && merchant.isFromProvider) ...[
            Text(strings.providerHint, style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: _nameController,
            decoration: InputDecoration(labelText: strings.name),
            textCapitalization: TextCapitalization.words,
            validator: (name) => (name ?? '').trim().isEmpty ? strings.nameMissing : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _websiteController,
            decoration: InputDecoration(
              labelText: strings.website,
              helperText: strings.websiteHint,
              helperMaxLines: 3,
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
          ),
          const SizedBox(height: 16),
          Text(strings.color, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final color in _colors)
                ColorChoiceButton(
                  hex: color,
                  selected: color.toLowerCase() == _color?.toLowerCase(),
                  onTap: () => setState(() => _color = color),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
