import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'account_logo.dart';
import 'account_manage_service.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'managed_account.dart';
import 'phone_files.dart';
import 'server_page.dart';
import 'strings/managed_account_strings.dart';

/// Chooses, uploads or removes the icon of an account, and closes then.
class AccountLogoScreen extends StatelessWidget {
  final ManagedAccount account;
  final AccountManageService service;
  final PhoneFiles files;

  const AccountLogoScreen({
    super.key,
    required this.account,
    required this.service,
    this.files = const PhoneFiles(),
  });

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return ServerPage<List<LogoCandidate>>(
      title: strings.icon,
      load: (accessToken) => service.fetchLogos(accessToken: accessToken, id: account.id),
      failure: strings.failure,
      builder: (_, candidates, __) => _LogoChoice(
        account: account,
        candidates: candidates,
        service: service,
        files: files,
      ),
    );
  }
}

class _LogoChoice extends StatefulWidget {
  final ManagedAccount account;
  final List<LogoCandidate> candidates;
  final AccountManageService service;
  final PhoneFiles files;

  const _LogoChoice({
    required this.account,
    required this.candidates,
    required this.service,
    required this.files,
  });

  @override
  State<_LogoChoice> createState() => _LogoChoiceState();
}

class _LogoChoiceState extends State<_LogoChoice> with ServerScreen {
  static const _imageTypes = [
    'image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/x-icon', //
    'image/vnd.microsoft.icon',
  ];

  bool _isBusy = false;

  /// Runs [change], which completes with false when the user backed out.
  Future<void> _change(Future<bool> Function(String accessToken) change) async {
    if (_isBusy) return;
    final strings = ManagedAccountStrings.of(context);
    setState(() => _isBusy = true);
    try {
      final token = await accessToken();
      if (token == null) return;
      final isChanged = await change(token);
      if (!isChanged) return;
      showMessage(strings.changesSaved);
      if (mounted && isOnTop) Navigator.of(context).pop();
    } on UnconfirmedWriteException {
      showError(strings.unconfirmed);
    } on ForkApiException catch (e) {
      showError(strings.failure(e));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _choose(LogoCandidate candidate) => _change((token) async {
        await widget.service.chooseLogo(
          accessToken: token,
          id: widget.account.id,
          choice: candidate.choice,
        );
        return true;
      });

  Future<void> _remove() => _change((token) async {
        await widget.service.removeLogo(accessToken: token, id: widget.account.id);
        return true;
      });

  Future<void> _upload() {
    final strings = ManagedAccountStrings.of(context);
    return _change((token) async {
      PickedFile? picked;
      try {
        picked = await widget.files.pick(
          mimeTypes: _imageTypes,
          maxBytes: AccountManageService.maxLogoBytes,
        );
        if (picked == null) return false;
        if (!AccountManageService.canBeLogo(picked)) {
          showError(strings.wrongIconType);
          return false;
        }
        await widget.service.uploadLogo(
          accessToken: token,
          id: widget.account.id,
          picked: picked,
        );
        return true;
      } on PhoneFilesException catch (e) {
        showError(switch (e.reason) {
          PhoneFilesFailure.unavailable => strings.filesUnavailable,
          PhoneFilesFailure.tooLarge => strings.iconTooLarge,
          PhoneFilesFailure.failed => strings.fileUnreadable,
        });
        return false;
      } on FileSystemException {
        showError(strings.fileUnreadable);
        return false;
      } finally {
        if (picked != null) await widget.files.delete(picked.file);
      }
    });
  }

  static ImageProvider _imageOf(LogoCandidate candidate) {
    final embedded = candidate.image.data;
    if (embedded != null) return MemoryImage(embedded.contentAsBytes());
    return NetworkImage(candidate.image.toString());
  }

  @override
  Widget build(BuildContext context) {
    final strings = ManagedAccountStrings.of(context);
    return CollapsingPage(
      title: strings.icon,
      belowHeader: _isBusy ? const LinearProgressIndicator() : null,
      slivers: [
        if (widget.candidates.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(SureSpacing.xl),
              child: Text(strings.noIconsFound),
            ),
          ),
        RowSection(
          rows: [
            for (final candidate in widget.candidates)
              ListTile(
                leading: LogoPicture(
                  image: _imageOf(candidate),
                  placeholder: const RowIcon(Icons.image_outlined),
                ),
                title: Text(candidate.label),
                subtitle: candidate.isCurrent ? Text(strings.currentIcon) : null,
                trailing: candidate.isCurrent ? const Icon(Icons.check) : null,
                enabled: !_isBusy,
                onTap: () => _choose(candidate),
              ),
          ],
        ),
        RowSection(
          rows: [
            ListTile(
              leading: const RowIcon(Icons.upload_file),
              title: Text(strings.uploadIcon),
              subtitle: Text(strings.uploadIconHint),
              enabled: !_isBusy,
              onTap: _upload,
            ),
            if (widget.account.hasRemovableLogo)
              ListTile(
                leading: const RowIcon(Icons.delete_outline),
                title: Text(strings.removeIcon),
                enabled: !_isBusy,
                onTap: _remove,
              ),
          ],
        ),
        const PageEndGap(),
      ],
    );
  }
}
