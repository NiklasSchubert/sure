import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../theme/sure_spacing.dart';
import 'account_settings.dart';
import 'account_settings_page.dart';
import 'account_settings_service.dart';
import 'account_settings_store.dart';
import 'busy.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'phone_files.dart';
import 'setting_text_form.dart';
import 'strings/account_settings_strings.dart';
import 'strings/import_export_strings.dart';
import 'user_avatar.dart';

class ProfileSettingsScreen extends StatefulWidget {
  final AccountSettingsStore? store;
  final PhoneFiles files;

  /// Loads the picture, for tests.
  final http.Client? pictureClient;

  const ProfileSettingsScreen({
    super.key,
    this.store,
    this.files = const PhoneFiles(),
    this.pictureClient,
  });

  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<ProfileSettingsScreen>
    with ServerScreen, AccountSettingsPage {
  static const _pictureField = 'picture';
  static const _resendField = 'email_confirmation';
  static const _bytesPerMegabyte = 1024 * 1024;

  bool _isPicking = false;

  @override
  late final AccountSettingsStore store = widget.store ?? AccountSettingsStore.instance;

  Future<void> _changePicture() async {
    if (_isPicking) return;
    _isPicking = true;
    final strings = AccountSettingsStrings.of(context);
    final fileStrings = ImportExportStrings.of(context);
    const maxMegabytes = AccountSettingsService.maxPictureMegabytes;
    PickedFile? picked;
    try {
      picked = await widget.files.pick(
        mimeTypes: const ['image/jpeg', 'image/png'],
        maxBytes: maxMegabytes * _bytesPerMegabyte,
      );
      final file = picked;
      if (file == null || !mounted) return;
      if (AccountSettingsService.pictureType(file) == null) return showError(strings.pictureType);
      await save(_pictureField, (token) => store.uploadPicture(token, file));
    } on PhoneFilesException catch (e) {
      showError(fileStrings.fileFailure(e.reason, maxMegabytes: maxMegabytes));
    } on FileSystemException {
      showError(fileStrings.fileFailed);
    } finally {
      _isPicking = false;
      if (picked != null) await widget.files.delete(picked.file);
    }
  }

  Future<void> _removePicture() async {
    final strings = AccountSettingsStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.removePictureQuestion,
      explanation: strings.removePictureExplanation,
      action: strings.removePicture,
      isDestructive: true,
    );
    if (confirmed && mounted) await save(_pictureField, store.removePicture);
  }

  void _editName(UserSettings user) {
    final strings = AccountSettingsStrings.of(context);
    unawaited(openTexts(
      title: strings.name,
      field: 'name',
      texts: [
        SettingText(label: strings.firstName, initial: user.firstName),
        SettingText(label: strings.lastName, initial: user.lastName),
      ],
      request: (token, entered) => store.updateUser(token, {
        'first_name': entered.first,
        'last_name': entered.last,
      }),
    ));
  }

  void _editEmail(UserSettings user) {
    final strings = AccountSettingsStrings.of(context);
    unawaited(openTexts(
      title: strings.email,
      field: 'email',
      texts: [
        SettingText(
          label: strings.email,
          initial: user.email,
          hint: strings.emailHint,
          isEmail: true,
        ),
      ],
      request: (token, entered) => store.changeEmail(token, entered.single),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AccountSettingsStrings.of(context);
    return buildPage(
      context,
      title: strings.profile,
      sections: (user, _, __) {
        final fullName = [user.firstName, user.lastName].nonNulls.join(' ');
        return [
          SliverToBoxAdapter(child: _buildPicture(strings, user)),
          RowSection(
            rows: [
              settingRow(
                title: strings.name,
                shown: fullName.isEmpty ? strings.notSet : fullName,
                onTap: () => _editName(user),
              ),
              settingRow(title: strings.email, shown: user.email, onTap: () => _editEmail(user)),
              if (user.unconfirmedEmail case final address?) _buildPendingEmail(strings, address),
              settingRow(title: strings.role, shown: strings.roleName(user.role), onTap: null),
            ],
          ),
        ];
      },
    );
  }

  Widget _buildPicture(AccountSettingsStrings strings, UserSettings user) {
    return Padding(
      padding: const EdgeInsets.all(SureSpacing.xl),
      child: Column(
        spacing: SureSpacing.md,
        children: [
          UserAvatar(user: user, client: widget.pictureClient),
          OverflowBar(
            alignment: MainAxisAlignment.center,
            overflowAlignment: OverflowBarAlignment.center,
            spacing: SureSpacing.md,
            children: [
              TextButton(
                onPressed: canSave ? _changePicture : null,
                child: BusyLabel(
                  user.pictureId == null ? strings.addPicture : strings.changePicture,
                  isBusy: isSavingField(_pictureField),
                ),
              ),
              if (user.pictureId != null)
                TextButton(
                  onPressed: canSave ? _removePicture : null,
                  child: Text(strings.removePicture),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPendingEmail(AccountSettingsStrings strings, String address) {
    return ListTile(
      leading: const Icon(Icons.mark_email_unread_outlined),
      title: Text(strings.emailPending(address)),
      subtitle: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: canSave
              ? () => save(
                    _resendField,
                    store.resendEmailConfirmation,
                    doneMessage: strings.confirmationSent,
                  )
              : null,
          child: BusyLabel(strings.resendConfirmation, isBusy: isSavingField(_resendField)),
        ),
      ),
    );
  }
}
