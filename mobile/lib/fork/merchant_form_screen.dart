import 'dart:math';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'category_avatar.dart';
import 'managed_merchant.dart';
import 'merchant_edit_service.dart';
import 'merchant_logo.dart';
import 'strings/merchant_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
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

  const MerchantFormScreen({super.key, this.merchant, required this.onSave});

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
  bool _isSaving = false;
  String? _error;

  bool get _hasUnsavedEdits =>
      !_isSaving &&
      (_nameController.text.trim() != (widget.merchant?.name ?? '') ||
          _websiteController.text.trim() != (widget.merchant?.websiteUrl ?? '') ||
          _color != _initialColor);

  @override
  void dispose() {
    _nameController.dispose();
    _websiteController.dispose();
    super.dispose();
  }

  // Imports take colors outside the palette; keep the one it has
  List<String> _offeredColors() {
    final current = widget.merchant?.color;
    final isCustom = current != null && !merchantColors.contains(current.toLowerCase());
    return [if (isCustom) current, ...merchantColors];
  }

  Future<void> _save() async {
    if (_isSaving || _formKey.currentState?.validate() != true) return;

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
        ),
      );
      if (saved && isOpen()) navigator.pop();
    } on ForkApiException catch (e) {
      if (isOpen()) {
        setState(() => _error = strings.failure(e));
      } else {
        messenger.showSnackBar(SnackBar(content: Text(strings.failure(e))));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildAvatar() {
    return ValueListenableBuilder(
      valueListenable: _nameController,
      builder: (_, name, __) => MerchantAvatar(
        size: 72,
        merchant: ManagedMerchant(
          id: widget.merchant?.id ?? '',
          name: name.text,
          color: _color,
          logoUrl: widget.merchant?.logoUrl,
        ),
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
    final error = _error;

    return Scaffold(
      appBar: AppBar(
        title: SyncStatusTitle(
          title: merchant == null ? strings.newMerchant : strings.editMerchant,
        ),
      ),
      // Nothing may open on top of the form while it saves
      body: AbsorbPointer(
        absorbing: _isSaving,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16).aboveSystemBar(context),
            children: [
              Center(child: _buildAvatar()),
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
                    _ColorSwatch(
                      hex: color,
                      selected: color.toLowerCase() == _color?.toLowerCase(),
                      onTap: () => setState(() => _color = color),
                    ),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: 16),
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: BusyLabel(AppLocalizations.of(context).commonSave, isBusy: _isSaving),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  final String hex;
  final bool selected;
  final VoidCallback onTap;

  const _ColorSwatch({required this.hex, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: hex,
      isSelected: selected,
      icon: CircleAvatar(
        radius: 16,
        backgroundColor: parseHexColor(hex),
        child: selected ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
      ),
      onPressed: onTap,
    );
  }
}
