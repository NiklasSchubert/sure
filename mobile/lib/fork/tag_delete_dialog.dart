import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/transaction_tag.dart';
import 'strings/tag_strings.dart';

/// The user's decision to delete a tag, without a [replacement] when what
/// carries the tag should just lose it.
class TagDeletion {
  final TransactionTag? replacement;

  const TagDeletion(this.replacement);
}

/// Asks whether to delete [tag] and which of [tags] takes its place. Completes
/// with null when cancelled.
Future<TagDeletion?> confirmTagDeletion(
  BuildContext context, {
  required TransactionTag tag,
  required List<TransactionTag> tags,
  required Future<int?> transactionCount,
}) {
  return showDialog<TagDeletion>(
    context: context,
    builder: (_) => _TagDeleteDialog(
      tag: tag,
      replacements: tags.where((other) => other.id != tag.id).toList(),
      transactionCount: transactionCount,
    ),
  );
}

class _TagDeleteDialog extends StatefulWidget {
  final TransactionTag tag;
  final List<TransactionTag> replacements;
  final Future<int?> transactionCount;

  const _TagDeleteDialog({
    required this.tag,
    required this.replacements,
    required this.transactionCount,
  });

  @override
  State<_TagDeleteDialog> createState() => _TagDeleteDialogState();
}

class _TagDeleteDialogState extends State<_TagDeleteDialog> {
  TransactionTag? _replacement;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strings = TagStrings.of(context);

    return AlertDialog(
      title: Text(strings.deleteQuestion(widget.tag.name)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FutureBuilder<int?>(
              future: widget.transactionCount,
              builder: (_, snapshot) {
                final count = snapshot.data;
                if (count == null) return const SizedBox.shrink();
                return Text(strings.affectedTransactions(count));
              },
            ),
            Text(strings.deletionExplanation),
            if (widget.replacements.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<TransactionTag?>(
                value: _replacement,
                isExpanded: true,
                style: Theme.of(context).textTheme.bodyLarge,
                decoration: InputDecoration(labelText: strings.replacement),
                items: [
                  DropdownMenuItem(value: null, child: Text(strings.noReplacement)),
                  for (final tag in widget.replacements)
                    DropdownMenuItem(value: tag, child: Text(tag.name)),
                ],
                onChanged: (replacement) => setState(() => _replacement = replacement),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(TagDeletion(_replacement)),
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: Text(l.commonDelete),
        ),
      ],
    );
  }
}
