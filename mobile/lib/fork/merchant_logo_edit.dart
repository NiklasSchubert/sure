import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import 'managed_merchant.dart';
import 'merchant_logo.dart';
import 'phone_files.dart';
import 'strings/import_export_strings.dart';
import 'strings/merchant_strings.dart';

/// What the merchant form does to the uploaded logo.
sealed class MerchantLogoEdit {
  const MerchantLogoEdit();
}

class NewMerchantLogo extends MerchantLogoEdit {
  final PickedFile picked;

  const NewMerchantLogo(this.picked);
}

class RemovedMerchantLogo extends MerchantLogoEdit {
  const RemovedMerchantLogo();
}

/// The logo in the merchant form, with buttons to choose another one.
class MerchantLogoField extends StatefulWidget {
  static const _maxMegabytes = 5;
  static const extensions = {'.jpg', '.jpeg', '.png', '.webp'};
  static const _pickedTypes = ['image/jpeg', 'image/png', 'image/webp'];
  static const _size = 72.0;

  /// As the form shows it by now, with the logo it was opened with.
  final ManagedMerchant merchant;
  final MerchantLogoEdit? edit;

  /// Not for merchants from a provider.
  final bool canEdit;
  final ValueChanged<MerchantLogoEdit?> onEdited;
  final PhoneFiles files;

  const MerchantLogoField({
    super.key,
    required this.merchant,
    required this.edit,
    required this.canEdit,
    required this.onEdited,
    required this.files,
  });

  @override
  State<MerchantLogoField> createState() => _MerchantLogoFieldState();
}

class _MerchantLogoFieldState extends State<MerchantLogoField> {
  bool _isPicking = false;
  String? _error;

  Future<void> _pick() async {
    if (_isPicking) return;
    final strings = MerchantStrings.of(context);
    final fileStrings = ImportExportStrings.of(context);
    setState(() {
      _isPicking = true;
      _error = null;
    });

    String? error;
    try {
      final picked = await widget.files.pick(
        mimeTypes: MerchantLogoField._pickedTypes,
        maxBytes: MerchantLogoField._maxMegabytes * 1024 * 1024,
      );
      if (picked == null) return;
      final isPicture = MerchantLogoField.extensions.contains(picked.extension);
      if (mounted && isPicture) return widget.onEdited(NewMerchantLogo(picked));

      await widget.files.delete(picked.file);
      error = strings.logoWrongType;
    } on PhoneFilesException catch (e) {
      error = fileStrings.fileFailure(e.reason, maxMegabytes: MerchantLogoField._maxMegabytes);
    } finally {
      if (mounted) {
        setState(() {
          _isPicking = false;
          _error = error;
        });
      }
    }
  }

  Widget _buildLogo() {
    final edit = widget.edit;
    final merchant = widget.merchant;
    final avatar = MerchantAvatar(
      size: MerchantLogoField._size,
      merchant: edit is RemovedMerchantLogo ? merchant.withoutLogo() : merchant,
    );
    if (edit is! NewMerchantLogo) return avatar;

    return ClipOval(
      child: Image.file(
        edit.picked.file,
        width: MerchantLogoField._size,
        height: MerchantLogoField._size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => avatar,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = MerchantStrings.of(context);
    final theme = Theme.of(context);
    final edit = widget.edit;
    final isRemoved = edit is RemovedMerchantLogo;
    final canRemove = widget.merchant.hasUploadedLogo && !isRemoved && edit == null;

    return Column(
      children: [
        _buildLogo(),
        if (widget.canEdit) ...[
          const SizedBox(height: SureSpacing.md),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: SureSpacing.md,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.image_outlined),
                label: Text(strings.chooseLogo),
                onPressed: _isPicking ? null : _pick,
              ),
              if (canRemove)
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: Text(strings.removeLogo),
                  onPressed: () => widget.onEdited(const RemovedMerchantLogo()),
                ),
              if (edit != null)
                TextButton.icon(
                  icon: const Icon(Icons.undo),
                  label: Text(strings.keepLogo),
                  onPressed: () => widget.onEdited(null),
                ),
            ],
          ),
          Text(
            _error ?? strings.logoHint(MerchantLogoField._maxMegabytes),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: _error == null ? null : theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}
