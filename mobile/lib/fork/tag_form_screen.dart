import 'dart:math';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/transaction_tag.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'category_avatar.dart';
import 'strings/tag_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
import 'tag_dot.dart';
import 'tag_edit_service.dart';
import 'unsaved_edits_guard.dart';

/// The palette the web offers, Tag::COLORS.
const tagColors = [
  '#e99537', '#4da568', '#6471eb', '#db5a54', '#df4e92',
  '#c44fe9', '#eb5429', '#61c9ea', '#805dee', '#6ad28a',
];

/// Creates a tag, or edits [tag]. The user may leave while it saves.
class TagFormScreen extends StatefulWidget {
  final TransactionTag? tag;

  /// Completes with false when it was not saved and the user knows why. May
  /// throw [ForkApiException], which the form shows.
  final Future<bool> Function(TagDraft draft) onSave;

  const TagFormScreen({super.key, this.tag, required this.onSave});

  @override
  State<TagFormScreen> createState() => _TagFormScreenState();
}

class _TagFormScreenState extends State<TagFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.tag?.name);
  late final List<String> _colors = _offeredColors();
  // A new tag starts with any color, as on the web
  late final String _initialColor =
      widget.tag?.color ?? tagColors[Random().nextInt(tagColors.length)];
  late String _color = _initialColor;
  bool _isSaving = false;
  String? _error;

  bool get _hasUnsavedEdits =>
      !_isSaving &&
      (_nameController.text.trim() != (widget.tag?.name ?? '') || _color != _initialColor);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  // The API also takes colors outside the palette; keep the one it has
  List<String> _offeredColors() {
    final current = widget.tag?.color;
    final isCustom = current != null && !tagColors.contains(current.toLowerCase());
    return [if (isCustom) current, ...tagColors];
  }

  Future<void> _save() async {
    if (_isSaving || _formKey.currentState?.validate() != true) return;

    final strings = TagStrings.of(context);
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
      final draft = TagDraft(name: _nameController.text.trim(), color: _color);
      final saved = await widget.onSave(draft);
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

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_nameController],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = TagStrings.of(context);
    final error = _error;

    return Scaffold(
      appBar: AppBar(
        title: SyncStatusTitle(title: widget.tag == null ? strings.newTag : strings.editTag),
      ),
      // Nothing may change in the form while it saves
      body: AbsorbPointer(
        absorbing: _isSaving,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16).aboveSystemBar(context),
            children: [
              Center(child: TagDot(color: _color, radius: 24)),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                // AbsorbPointer does not stop the keyboard
                readOnly: _isSaving,
                decoration: InputDecoration(labelText: strings.name),
                textCapitalization: TextCapitalization.sentences,
                validator: (name) => (name ?? '').trim().isEmpty ? strings.nameMissing : null,
              ),
              const SizedBox(height: 16),
              Text(strings.color, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final color in _colors)
                    _ColorSwatch(
                      hex: color,
                      selected: color.toLowerCase() == _color.toLowerCase(),
                      onTap: () => setState(() => _color = color),
                    ),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: 16),
                Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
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
