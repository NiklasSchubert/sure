import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../services/api_config.dart';
import 'account_security_service.dart';
import 'bank_sync_scope.dart';
import 'device_locale.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'open_link.dart';
import 'password_form.dart';
import 'server_details_page.dart';
import 'strings/security_strings.dart';
import 'two_factor_disable_sheet.dart';
import 'two_factor_setup_screen.dart';

class SecuritySettingsScreen extends StatefulWidget {
  final http.Client? client;
  final OpenLink openLink;

  const SecuritySettingsScreen({super.key, this.client, this.openLink = openLinkOutside});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen>
    with ServerScreen, ServerDetailsPage<SecuritySettingsScreen, AccountSecurity> {
  late final _service = AccountSecurityService(client: widget.client);

  @override
  Future<AccountSecurity> fetchDetails(String accessToken) =>
      _service.fetch(accessToken: accessToken);

  Future<void> _open(WidgetBuilder page) async {
    await Navigator.of(context).push(BankSyncScope.route<void>(context, page));
    await reload();
  }

  Future<void> _turnOffTwoFactor() async {
    await showTwoFactorDisableSheet(context, service: _service);
    await reload();
  }

  Future<void> _disconnect(SsoIdentity identity) async {
    final strings = SecurityStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.disconnectQuestion(identity.name),
      explanation: strings.disconnectExplanation,
      action: strings.disconnect,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await change(
      (token) => _service.disconnectSso(accessToken: token, identityId: identity.id),
      doneMessage: strings.disconnected(identity.name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = SecurityStrings.of(context);
    return buildPage(
      context,
      title: strings.title,
      sections: (security) => [
        RowSection(
          rows: [
            _passwordRow(strings, security),
            _twoFactorRow(strings, security),
            ListTile(
              title: Text(strings.passkeys),
              subtitle: Text(strings.passkeysHint),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => openPage(
                widget.openLink,
                Uri.parse('${ApiConfig.baseUrl}/settings/security'),
              ),
            ),
          ],
        ),
        RowSection(
          title: strings.linkedAccounts,
          rows: [
            for (final identity in security.ssoIdentities)
              _identityRow(strings, identity, isDisconnectable: security.isSsoDisconnectable),
          ],
        ),
      ],
    );
  }

  Widget _row({required String title, required String hint, required VoidCallback? onTap}) =>
      ListTile(
        title: Text(title),
        subtitle: Text(hint),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: canChange ? onTap : null,
      );

  Widget _passwordRow(SecurityStrings strings, AccountSecurity security) {
    // Without a password there is none to confirm the change with
    final isChangeable = security.hasPassword && security.isPasswordChangeable;
    return _row(
      title: strings.changePassword,
      hint: isChangeable ? strings.changePasswordHint : strings.managedElsewhere,
      onTap: isChangeable ? () => _open((_) => PasswordForm(service: _service)) : null,
    );
  }

  Widget _twoFactorRow(SecurityStrings strings, AccountSecurity security) {
    if (!security.hasPassword) {
      return _row(title: strings.twoFactor, hint: strings.managedElsewhere, onTap: null);
    }
    if (security.hasTwoFactor) {
      return _row(title: strings.twoFactor, hint: strings.twoFactorOn, onTap: _turnOffTwoFactor);
    }
    if (!security.isTwoFactorAvailable) {
      return _row(title: strings.twoFactor, hint: strings.twoFactorUnavailable, onTap: null);
    }
    return _row(
      title: strings.twoFactor,
      hint: strings.twoFactorOff,
      onTap: () => _open(
        (_) => TwoFactorSetupScreen(service: _service, openLink: widget.openLink),
      ),
    );
  }

  Widget _identityRow(
    SecurityStrings strings,
    SsoIdentity identity, {
    required bool isDisconnectable,
  }) {
    final lastUsedAt = identity.lastUsedAt;
    final usage = lastUsedAt == null
        ? strings.neverUsed
        : strings.lastUsed(DateFormat.yMMMd(deviceLocale).format(lastUsedAt));
    final details = [
      identity.email ?? strings.noEmail,
      usage,
      if (!isDisconnectable) strings.onlySignIn,
    ];
    return ListTile(
      title: Text(identity.name),
      subtitle: Text(details.join('\n')),
      trailing: isDisconnectable
          ? IconButton(
              icon: const Icon(Icons.link_off),
              tooltip: strings.disconnect,
              onPressed: canChange ? () => _disconnect(identity) : null,
            )
          : null,
    );
  }
}
