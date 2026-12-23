import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import 'busy.dart';
import 'strings/upstream_texts.dart';

/// Asks whether to turn on the assistant and stays open until the server has
/// done it. Completes with true once it is on.
Future<bool> askToEnableAi(BuildContext context) async {
  final enabled = await showDialog<bool>(
    context: context,
    builder: (_) => const _EnableAiDialog(),
  );
  return enabled ?? false;
}

class _EnableAiDialog extends StatefulWidget {
  const _EnableAiDialog();

  @override
  State<_EnableAiDialog> createState() => _EnableAiDialogState();
}

class _EnableAiDialogState extends State<_EnableAiDialog> {
  bool _isEnabling = false;
  String? _failure;

  Future<void> _enable() async {
    if (_isEnabling) return;
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final locale = Localizations.localeOf(context);
    final unknownFailure = AppLocalizations.of(context).navEnableAiChatFailed;
    final route = ModalRoute.of(context);
    setState(() {
      _isEnabling = true;
      _failure = null;
    });
    final isEnabled = await auth.enableAi();
    // A dismissed dialog stays mounted while it fades away
    final isOpen = route?.isCurrent ?? false;
    if (isEnabled) {
      if (isOpen) navigator.pop(true);
      return;
    }

    final failure = translatedTo(locale, auth.errorMessage ?? unknownFailure);
    if (!mounted || !isOpen) {
      messenger.showSnackBar(SnackBar(content: Text(failure)));
      return;
    }
    setState(() {
      _isEnabling = false;
      _failure = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final failure = _failure;
    return AlertDialog(
      title: Text(l.navEnableAiChatTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.navEnableAiChatContent),
          if (failure != null) ...[
            const SizedBox(height: 12),
            Text(
              failure,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.navEnableAiChatNotNow),
        ),
        FilledButton(
          onPressed: _isEnabling ? null : _enable,
          child: BusyLabel(l.navEnableAiChatConfirm, isBusy: _isEnabling),
        ),
      ],
    );
  }
}
