import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/log_service.dart';
import '../services/offline_storage_service.dart';
import 'account_settings_store.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'household_members_service.dart';
import 'import_export_widgets.dart';
import 'session.dart';
import 'strings/account_settings_strings.dart';
import 'strings/household_members_strings.dart';

/// Hidden from those the app knows not to be an admin, as the server refuses them.
class SampleDataResetTile extends StatefulWidget {
  /// False while another action of the settings runs.
  final bool isEnabled;

  const SampleDataResetTile({super.key, required this.isEnabled});

  @override
  State<SampleDataResetTile> createState() => _SampleDataResetTileState();
}

class _SampleDataResetTileState extends State<SampleDataResetTile> with ServerScreen {
  static const _adminRoles = {'admin', 'super_admin'};

  final _settings = AccountSettingsStore.instance;
  bool _isResetting = false;

  @override
  void initState() {
    super.initState();
    _settings.open();
  }

  Future<void> _confirmReset() async {
    final strings = HouseholdMembersStrings.of(context);
    final confirmed = await confirmAction(
      context,
      title: strings.sampleDataQuestion,
      explanation: strings.sampleDataExplanation,
      action: strings.sampleDataAction,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isResetting = true);
    await _reset();
    if (mounted) setState(() => _isResetting = false);
  }

  Future<void> _reset() async {
    final strings = HouseholdMembersStrings.of(context);
    final settingsStrings = AccountSettingsStrings.of(context);
    final auth = context.read<AuthProvider>();
    final session = Session.current;
    final token = await accessToken();
    if (token == null || session.isOver) return;

    try {
      await HouseholdMembersService().resetWithSampleData(accessToken: token);
    } on ForkApiException catch (e) {
      if (session.isOver) return;
      return showError(
        e.mayHaveSucceeded ? strings.sampleDataUnanswered : settingsStrings.failure(e),
      );
    }
    if (session.isOver) return;
    showMessage(strings.sampleDataStarted);
    try {
      await OfflineStorageService().clearAllData();
    } catch (e) {
      LogService.instance.error('SampleData', 'Could not clear the phone: ${e.runtimeType}');
    }
    if (!session.isOver) await auth.logout();
  }

  @override
  Widget build(BuildContext context) {
    final strings = HouseholdMembersStrings.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final role = _settings.user?.role;
        final isKnownToBeRefused = role != null && !_adminRoles.contains(role);
        if (isKnownToBeRefused) return const SizedBox.shrink();
        return ListTile(
          leading: Icon(Icons.auto_awesome_outlined, color: errorColor),
          title: Text(strings.sampleData),
          subtitle: Text(strings.sampleDataSubtitle),
          trailing: _isResetting ? const BusySpinner() : null,
          enabled: widget.isEnabled && !_isResetting,
          onTap: _confirmReset,
        );
      },
    );
  }
}
