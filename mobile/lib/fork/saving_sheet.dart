import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'busy.dart';

/// A sheet opened with `showFormSheet` that saves what was typed into it, and
/// keeps that until the server took it. Pass [isSaving] as `staysOpen` to its
/// `UnsavedEditsGuard`.
mixin SavingSheet<W extends StatefulWidget> on State<W> {
  bool _isSaving = false;
  String? _failure;

  bool get isSaving => _isSaving;
  String? get failure => _failure;

  /// Closes the sheet once [save] is through. Stays open with the reason when
  /// [save] completes with one.
  Future<void> closeOnceSaved(Future<String?> Function() save) async {
    if (_isSaving) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    setState(() {
      _isSaving = true;
      _failure = null;
    });
    final failure = await save();

    // Signing out closes even a sheet that is saving
    final isOpen = mounted && (route?.isCurrent ?? false);
    if (!isOpen) return;
    if (failure == null) {
      navigator.pop();
      return;
    }
    setState(() {
      _isSaving = false;
      _failure = failure;
    });
  }
}

/// The button of a [SavingSheet], below why the last try failed.
class SheetSaveButton extends StatelessWidget {
  final String label;
  final bool isSaving;
  final String? failure;
  final VoidCallback onSave;

  const SheetSaveButton({
    super.key,
    required this.label,
    required this.isSaving,
    required this.failure,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (failure != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(failure, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
          const SizedBox(height: SureSpacing.lg),
        ],
        FilledButton(
          onPressed: isSaving ? null : onSave,
          child: BusyLabel(label, isBusy: isSaving),
        ),
      ],
    );
  }
}
