import 'package:flutter/material.dart';

import '../models/transaction_tag.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'strings/bulk_edit_strings.dart';
import 'strings/tag_strings.dart';
import 'tag_cache.dart';

/// Completes with the picked tag ids, or null when dismissed without applying.
/// [onNewTag] lets the user create a tag, which is then offered and selected.
/// [refresh] brings [cache] up to date while the sheet is open and may throw a
/// [ForkApiException]. With it, tags that the cache no longer has disappear
/// unless they were selected before.
Future<Set<String>?> showTagPicker(
  BuildContext context, {
  required Map<String, String> tagNamesById,
  required Set<String> selectedIds,
  required void Function(ValueChanged<TransactionTag> onCreated) onNewTag,
  Future<void> Function()? refresh,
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
      refresh: refresh,
      cache: cache ?? TagCache.instance,
    ),
  );
}

class _TagPickerSheet extends StatefulWidget {
  final Map<String, String> tagNamesById;
  final Set<String> initialIds;
  final void Function(ValueChanged<TransactionTag> onCreated) onNewTag;
  final Future<void> Function()? refresh;
  final TagCache cache;

  const _TagPickerSheet({
    required this.tagNamesById,
    required this.initialIds,
    required this.onNewTag,
    required this.refresh,
    required this.cache,
  });

  @override
  State<_TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends State<_TagPickerSheet> {
  late Map<String, String> _tagNamesById = widget.tagNamesById;
  late Set<String> _selectedIds = widget.initialIds;
  Set<String> _createdIds = const {};
  late bool _isRefreshing = widget.refresh != null;
  ForkApiException? _failure;

  @override
  void initState() {
    super.initState();
    widget.cache.addListener(_showCached);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    widget.cache.removeListener(_showCached);
    super.dispose();
  }

  // Also brings a new tag whose answer got lost
  void _showCached() {
    final isCacheComplete = widget.refresh != null && widget.cache.hasList;
    final keptIds = isCacheComplete
        ? {...widget.initialIds, ..._createdIds}
        : _tagNamesById.keys.toSet();
    setState(() {
      _tagNamesById = {
        for (final MapEntry(key: id, value: name) in _tagNamesById.entries)
          if (keptIds.contains(id)) id: name,
        for (final tag in widget.cache.tags) tag.id: tag.name,
      };
      _selectedIds = _selectedIds.where(_tagNamesById.containsKey).toSet();
    });
  }

  Future<void> _refresh() async {
    final refresh = widget.refresh;
    if (refresh == null || !mounted) return;
    setState(() {
      _isRefreshing = true;
      _failure = null;
    });
    ForkApiException? failure;
    try {
      await refresh();
    } on ForkApiException catch (e) {
      failure = e;
    }
    if (!mounted) return;
    setState(() {
      _isRefreshing = false;
      _failure = failure;
    });
  }

  void _toggle(String id, bool selected) {
    setState(() {
      _selectedIds = selected ? {..._selectedIds, id} : _selectedIds.difference({id});
    });
  }

  void _addCreated(TransactionTag tag) {
    if (!mounted) return;
    setState(() {
      _createdIds = {..._createdIds, tag.id};
      _tagNamesById = {..._tagNamesById, tag.id: tag.name};
    });
    _toggle(tag.id, true);
  }

  /// Why there is no tag to pick.
  Widget _emptyState(BuildContext context) {
    if (_isRefreshing) return const Center(child: BusySpinner());
    final failure = _failure;
    if (failure == null) return Text(BulkEditStrings.of(context).noTags);

    final strings = TagStrings.of(context);
    final hasOwnReason = failure.isUnauthorized || failure.isNetworkError;
    return Column(
      spacing: 8,
      children: [
        Text(
          hasOwnReason ? strings.failure(failure) : strings.loadFailed,
          textAlign: TextAlign.center,
        ),
        RetryButton(onRetry: _refresh),
      ],
    );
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
                    ? _emptyState(context)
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
