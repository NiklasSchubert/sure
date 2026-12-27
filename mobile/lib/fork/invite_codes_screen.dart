import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'administration.dart';
import 'administration_page.dart';
import 'administration_service.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'strings/administration_strings.dart';

class InviteCodesScreen extends StatefulWidget {
  final AdministrationService service;

  const InviteCodesScreen({super.key, required this.service});

  @override
  State<InviteCodesScreen> createState() => _InviteCodesScreenState();
}

class _InviteCodesScreenState extends State<InviteCodesScreen>
    with ServerScreen, AdministrationPage<InviteCodesScreen, List<InviteCode>> {
  @override
  Future<List<InviteCode>> fetch(String token) =>
      widget.service.fetchInviteCodes(accessToken: token);

  Future<void> _create() => save('new', (token) async {
        final created = await widget.service.createInviteCode(accessToken: token);
        show([...?content, created]);
      });

  Future<void> _delete(InviteCode code) async {
    final strings = AdministrationStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.deleteInviteCodeQuestion,
      explanation: strings.deleteInviteCodeExplanation,
      action: AppLocalizations.of(context).commonDelete,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await save(code.id, (token) async {
      await widget.service.deleteInviteCode(accessToken: token, id: code.id);
      show([...?content?.where((other) => other.id != code.id)]);
    });
  }

  Future<void> _copy(InviteCode code) async {
    final copied = AdministrationStrings.of(context).copied;
    await Clipboard.setData(ClipboardData(text: code.token));
    showMessage(copied);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AdministrationStrings.of(context);
    return buildPage(
      title: strings.inviteCodes,
      floatingActionButton: canSave
          ? PageActionButton(onPressed: _create, icon: Icons.add, label: strings.newInviteCode)
          : null,
      slivers: (codes) => [
        if (codes.isEmpty)
          SliverToBoxAdapter(
            child: PageMessage(icon: Icons.key_outlined, title: strings.noInviteCodes),
          )
        else
          RowSection(
            rows: [
              for (final code in codes)
                ListTile(
                  title: Text(code.token),
                  subtitle: Text(strings.copy),
                  trailing: IconButton(
                    tooltip: AppLocalizations.of(context).commonDelete,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: canSave ? () => _delete(code) : null,
                  ),
                  onTap: () => unawaited(_copy(code)),
                ),
            ],
          ),
      ],
    );
  }
}
