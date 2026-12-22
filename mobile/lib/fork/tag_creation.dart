import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/transaction_tag.dart';
import '../providers/auth_provider.dart';
import 'bank_sync_scope.dart';
import 'strings/tag_strings.dart';
import 'tag_change_publisher.dart';
import 'tag_edit_service.dart';
import 'tag_form_screen.dart';

/// Opens the form for a new tag from outside the Tags screen. [onCreated] also
/// runs when the user left the form while it was saving.
void openNewTagForm(
  BuildContext context, {
  required ValueChanged<TransactionTag> onCreated,
  TagEditService? service,
  TagChangePublisher? publisher,
}) {
  final tagEditService = service ?? TagEditService();
  final tagChangePublisher = publisher ?? TagChangePublisher.of(context);
  final authProvider = context.read<AuthProvider>();
  final messenger = ScaffoldMessenger.of(context);
  final signInAgain = TagStrings.of(context).signInAgain;

  Future<bool> save(TagDraft draft) async {
    final token = await authProvider.getValidAccessToken();
    if (token == null) {
      messenger.showSnackBar(SnackBar(content: Text(signInAgain)));
      return false;
    }

    final created = await tagChangePublisher.write(
      () => tagEditService.create(accessToken: token, draft: draft),
      accessToken: token,
    );
    unawaited(
      tagChangePublisher.publish(accessToken: token, replacements: {created.id: created}),
    );
    onCreated(created);
    return true;
  }

  Navigator.of(context).push(
    BankSyncScope.route<void>(context, (_) => TagFormScreen(onSave: save)),
  );
}
