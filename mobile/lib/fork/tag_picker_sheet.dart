import 'package:flutter/material.dart';

import '../models/transaction_tag.dart';
import 'strings/bulk_edit_strings.dart';
import 'strings/tag_strings.dart';
import 'tag_cache.dart';

/// Completes with the picked tag ids, or null when dismissed without applying.
/// [onNewTag] lets the user create a tag, which is then offered and selected.
Future<Set<String>?> showTagPicker(
  BuildContext context, {
  required Map<String, String> tagNamesById,
  required Set<String> selectedIds,
  required void Function(ValueChanged<TransactionTag> onCreated) onNewTag,
  TagCache? cache,
}) {
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _TagPickerSheet(
      tagNamesById: tagNamesById,
      initialIds: selectedIds,
      onNewTag: onNewTag,
      cache: cache ?? TagCache.instance,
    ),
  );
}

class _TagPickerSheet extends StatefulWidget {
  final Map<String, String> tagNamesById;
  final Set<String> initialIds;
  final void Function(ValueChanged<TransactionTag> onCreated) onNewTag;
  final TagCache cache;

  const _TagPickerSheet({
    required this.tagNamesById,
    required this.initialIds,
    required this.onNewTag,
    required this.cache,
  });

  @override
  State<_TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends State<_TagPickerSheet> {
  late Map<String, String> _tagNamesById = widget.tagNamesById;
  late Set<String> _selectedIds = widget.initialIds;

  @override
  void initState() {
    super.initState();
    widget.cache.addListener(_addCached);
  }

  @override
  void dispose() {
    widget.cache.removeListener(_addCached);
    super.dispose();
  }

  // Also brings a new tag whose answer got lost
  void _addCached() {
    setState(() {
      _tagNamesById = {
        ..._tagNamesById,
        for (final tag in widget.cache.tags) tag.id: tag.name,
      };
    });
  }

  void _toggle(String id, bool selected) {
    setState(() {
      _selectedIds = selected ? {..._selectedIds, id} : _selectedIds.difference({id});
    });
  }

  void _addCreated(TransactionTag tag) {
    if (!mounted) return;
    setState(() => _tagNamesById = {..._tagNamesById, tag.id: tag.name});
    _toggle(tag.id, true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = BulkEditStrings.of(context);
    final byName = _tagNamesById.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final maxHeight = MediaQuery.of(context).size.height * 0.75;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: byName.isEmpty
                    ? Text(strings.noTags)
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final MapEntry(key: id, value: name) in byName)
                            FilterChip(
                              label: Text(name),
                              selected: _selectedIds.contains(id),
                              onSelected: (selected) => _toggle(id, selected),
                            ),
                        ],
                      ),
              ),
            ),
            Container(
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextButton.icon(
                onPressed: () => widget.onNewTag(_addCreated),
                icon: const Icon(Icons.add),
                label: Text(TagStrings.of(context).newTag),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_selectedIds),
                child: Text(strings.apply),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
