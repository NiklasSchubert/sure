import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/transaction_tag.dart';
import '../providers/auth_provider.dart';
import '../providers/tags_provider.dart';
import 'recurring_form_fields.dart';
import 'strings/tag_strings.dart';
import 'tag_cache.dart';
import 'tag_creation.dart';
import 'tag_picker_sheet.dart';

/// The tags both sides of a transfer get.
class TransferTagsField extends StatefulWidget {
  final Set<String> selectedIds;

  /// Names known from elsewhere, shown until the tags are loaded.
  final Map<String, String> namesById;
  final ValueChanged<Set<String>> onPicked;

  const TransferTagsField({
    super.key,
    required this.selectedIds,
    required this.onPicked,
    this.namesById = const {},
  });

  @override
  State<TransferTagsField> createState() => _TransferTagsFieldState();
}

class _TransferTagsFieldState extends State<TransferTagsField> {
  @override
  void initState() {
    super.initState();
    unawaited(TagCache.instance.load());
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  Future<void> _fetch() async {
    if (!mounted) return;
    final tags = context.read<TagsProvider>();
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (accessToken != null) await tags.fetchTags(accessToken: accessToken);
  }

  Map<String, String> _namesById(TagsProvider provider) {
    final List<TransactionTag> tags =
        provider.hasFetched ? provider.tags : TagCache.instance.tags;
    return {
      ...widget.namesById,
      for (final tag in tags) tag.id: tag.name,
    };
  }

  Future<void> _pick() async {
    final picked = await showTagPicker(
      context,
      tagNamesById: _namesById(context.read<TagsProvider>()),
      selectedIds: widget.selectedIds,
      onNewTag: (onCreated) => openNewTagForm(context, onCreated: onCreated),
    );
    if (picked != null && mounted) widget.onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TagsProvider>();
    return ListenableBuilder(
      listenable: TagCache.instance,
      builder: (context, _) {
        final namesById = _namesById(provider);
        final names = [for (final id in widget.selectedIds) namesById[id] ?? '…'];
        return RecurringTapField(
          label: TagStrings.of(context).title,
          text: names.isEmpty ? '–' : names.join(', '),
          icon: Icons.arrow_drop_down,
          onTap: _pick,
        );
      },
    );
  }
}
