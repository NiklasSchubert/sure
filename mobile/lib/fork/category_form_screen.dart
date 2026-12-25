import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'category_avatar.dart';
import 'category_edit_service.dart';
import 'category_icon_picker.dart';
import 'category_picker_sheet.dart';
import 'recurring_form_fields.dart';
import 'strings/category_management_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
import 'unsaved_edits_guard.dart';

/// The palette the web offers.
const categoryColors = [
  '#e99537', '#4da568', '#6471eb', '#db5a54', '#df4e92',
  '#c44fe9', '#eb5429', '#61c9ea', '#805dee', '#6ad28a',
];

/// Creates a category, or edits [category]. The user may leave while it saves.
class CategoryFormScreen extends StatefulWidget {
  final models.Category? category;
  final List<models.Category> categories;

  /// Completes with false when it was not saved and the user knows why. May
  /// throw [ForkApiException], which the form shows.
  final Future<bool> Function(CategoryDraft draft) onSave;

  const CategoryFormScreen({
    super.key,
    this.category,
    required this.categories,
    required this.onSave,
  });

  @override
  State<CategoryFormScreen> createState() => _CategoryFormScreenState();
}

class _CategoryFormScreenState extends State<CategoryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.category?.name);
  late final List<models.Category> _parents = _possibleParents();
  late final List<String> _colors = _offeredColors();
  late final String _initialColor = widget.category?.color ??
      categoryColors[widget.categories.length % categoryColors.length];
  late String _color = _initialColor;
  late String? _icon = widget.category?.icon;
  late String? _parentId = widget.category?.parent?.id;
  bool _isSaving = false;
  String? _error;

  bool get _hasSubcategories => (widget.category?.subcategoriesCount ?? 0) > 0;

  bool get _hasUnsavedEdits =>
      !_isSaving &&
      (_nameController.text.trim() != (widget.category?.name ?? '') ||
          _color != _initialColor ||
          _icon != widget.category?.icon ||
          _parentId != widget.category?.parent?.id);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  List<models.Category> _possibleParents() {
    if (_hasSubcategories) return const [];

    final topLevel =
        widget.categories.where((c) => c.parent == null && c.id != widget.category?.id);
    final current = widget.category?.parent;
    // An incomplete cached list may lack it
    final isCurrentMissing = current != null && topLevel.every((c) => c.id != current.id);
    return [...topLevel, if (isCurrentMissing) current]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  // The web also takes colors outside the palette; keep the one it has
  List<String> _offeredColors() {
    final current = widget.category?.color;
    final isCustom = current != null && !categoryColors.contains(current.toLowerCase());
    return [if (isCustom) current, ...categoryColors];
  }

  models.Category? get _parent => _parents.where((c) => c.id == _parentId).firstOrNull;

  String get _shownColor => _parent?.color ?? _color;

  Future<void> _pickParent() async {
    final strings = CategoryManagementStrings.of(context);
    final choice = await showCategoryPicker(
      context,
      categories: _parents,
      selectedCategoryId: _parentId,
      offersNew: false,
      title: strings.chooseParent,
      uncategorizedLabel: strings.noParent,
    );
    if (choice == null || !mounted) return;
    setState(() => _parentId = choice.categoryId);
  }

  Future<void> _pickIcon() async {
    final picked = await showCategoryIconPicker(context, selected: _icon);
    if (picked == null || !mounted) return;
    setState(() => _icon = picked);
  }

  Future<void> _save() async {
    if (_isSaving || _formKey.currentState?.validate() != true) return;

    final strings = CategoryManagementStrings.of(context);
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
        CategoryDraft(
          name: _nameController.text.trim(),
          color: _color,
          icon: _icon,
          parentId: _parentId,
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

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_nameController],
      hasUnsavedEdits: () => _hasUnsavedEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strings = CategoryManagementStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final error = _error;
    final preview = models.Category(id: '', name: '', color: _shownColor, icon: _icon);

    return Scaffold(
      appBar: AppBar(
        title: SyncStatusTitle(
          title: widget.category == null ? strings.newCategory : strings.editCategory,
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
              Center(child: CategoryAvatar(category: preview, size: 72)),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                decoration: InputDecoration(labelText: strings.name),
                textCapitalization: TextCapitalization.sentences,
                validator: (name) => (name ?? '').trim().isEmpty ? strings.nameMissing : null,
              ),
              const SizedBox(height: 16),
              if (_hasSubcategories)
                Text(strings.cannotHaveParent, style: textTheme.bodySmall)
              else
                RecurringTapField(
                  label: strings.parent,
                  text: _parent?.name ?? strings.noParent,
                  icon: Icons.arrow_drop_down,
                  onTap: _pickParent,
                ),
              const SizedBox(height: 16),
              RecurringTapField(
                label: strings.icon,
                text: _icon == null ? strings.iconFromName : strings.chooseIcon,
                icon: Icons.arrow_drop_down,
                onTap: _pickIcon,
              ),
              const SizedBox(height: 16),
              Text(strings.color, style: textTheme.titleSmall),
              const SizedBox(height: 8),
              if (_parentId != null)
                Text(strings.colorFromParent, style: textTheme.bodySmall)
              else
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
                child: BusyLabel(l.commonSave, isBusy: _isSaving),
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
