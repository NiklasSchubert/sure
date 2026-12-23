import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'device_locale.dart';
import 'system_bar_inset.dart';
import 'strings/import_export_strings.dart';

typedef OpenLink = Future<bool> Function(Uri uri);

Future<bool> openInBrowser(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

String formatFileSize(int bytes) {
  const bytesPerKilobyte = 1024;
  const bytesPerMegabyte = 1024 * 1024;
  final isSmall = bytes < bytesPerMegabyte;
  final size = bytes / (isSmall ? bytesPerKilobyte : bytesPerMegabyte);
  return '${NumberFormat('#,##0.#', deviceLocale).format(size)} ${isSmall ? 'KB' : 'MB'}';
}

/// An upload or download that is running.
class RunningTransfer {
  final cancellation = TransferCancellation();
  final progress = ValueNotifier<double>(0);
}

/// What the export, statement and import screens need of the app.
mixin ServerScreen<T extends StatefulWidget> on State<T> {
  // Kept, so that a user who left is still told what became of an action
  late ScaffoldMessengerState _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  /// For tests; null takes the token of the signed-in user.
  Future<String?> Function()? get accessTokenLoader;

  Future<String?> accessToken() async {
    final loader = accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) showMessage(ImportExportStrings.of(context).signInAgain);
    return token;
  }

  /// False once the user is leaving, also while the screen still closes.
  bool get isOnTop => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  void showMessage(String message) {
    _messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Opens a page of the web app, or says that it could not.
  Future<void> openPage(OpenLink openLink, Uri page) async {
    final failed = ImportExportStrings.of(context).openWebFailed;
    try {
      if (await openLink(page)) return;
    } on PlatformException {
      // Told below, like a link nothing on the phone opens
    }
    showMessage(failed);
  }
}

class TransferBar extends StatelessWidget {
  final RunningTransfer transfer;
  final String Function(int percent) label;

  /// Once everything is sent. Null for a download.
  final String? doneLabel;

  const TransferBar({super.key, required this.transfer, required this.label, this.doneLabel});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: transfer.progress,
      builder: (context, progress, _) {
        final waitingLabel = progress >= 1 ? doneLabel : null;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: waitingLabel == null ? progress : null),
            ListTile(
              title: Text(waitingLabel ?? label((progress * 100).floor())),
              trailing: TextButton(
                onPressed: transfer.cancellation.cancel,
                child: Text(AppLocalizations.of(context).commonCancel),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Shown above a list that could not be loaded again.
class OutdatedNotice extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const OutdatedNotice({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.cloud_off),
      title: Text(message),
      trailing: BusyAction(
        action: onRetry,
        builder: (context, retry) => TextButton(
          onPressed: retry,
          child: BusyLabel(AppLocalizations.of(context).commonTryAgain, isBusy: retry == null),
        ),
      ),
    );
  }
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String explanation,
  required String action,
  bool isDestructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(explanation),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(AppLocalizations.of(dialogContext).commonCancel),
        ),
        FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: SureColors.of(dialogContext).palette.buttonDestructive,
                )
              : null,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// [accountId] is null for the option to choose none.
typedef AccountChoice = ({String? accountId});

/// Null when dismissed.
Future<AccountChoice?> chooseAccount(
  BuildContext context, {
  required List<Account> accounts,
  String? hint,
  ({String title, String subtitle})? none,
}) {
  final sorted = [...accounts]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return showModalBottomSheet<AccountChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final strings = ImportExportStrings.of(sheetContext);
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 24).aboveSystemBar(sheetContext),
        children: [
          ListTile(
            title: Text(strings.chooseAccount, style: Theme.of(sheetContext).textTheme.titleMedium),
            subtitle: hint == null ? null : Text(hint),
          ),
          if (none != null)
            ListTile(
              title: Text(none.title),
              subtitle: Text(none.subtitle),
              onTap: () => Navigator.pop(sheetContext, (accountId: null)),
            ),
          if (sorted.isEmpty) ListTile(title: Text(strings.noAccounts)),
          for (final account in sorted)
            ListTile(
              title: Text(account.name),
              subtitle: Text(account.institutionName ?? account.currency),
              onTap: () => Navigator.pop(sheetContext, (accountId: account.id)),
            ),
        ],
      );
    },
  );
}
