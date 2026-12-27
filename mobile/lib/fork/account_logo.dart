import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'account_pages.dart';
import 'list_page_parts.dart';
import 'managed_account.dart';
import 'merchant_logo.dart';

/// The icon of the account, or that of its type.
class AccountLogo extends StatelessWidget {
  final ManagedAccount account;

  /// For tests.
  final http.Client? client;

  const AccountLogo({super.key, required this.account, this.client});

  @override
  Widget build(BuildContext context) {
    final placeholder = RowIcon(accountTypeIcon(account.account.accountType));
    final image = MerchantLogoImage.ofAccount(
      account.id,
      account.logoUrl,
      client: client,
      loadAccessToken: () async =>
          context.mounted ? await context.read<AuthProvider>().getValidAccessToken() : null,
    );
    if (image == null) return placeholder;
    return LogoPicture(image: image, placeholder: placeholder);
  }
}

class LogoPicture extends StatelessWidget {
  static const _size = 40.0;

  final ImageProvider image;
  final Widget placeholder;

  const LogoPicture({super.key, required this.image, required this.placeholder});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: _size,
      child: Image(
        image: image,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => placeholder,
        frameBuilder: (_, logo, frame, __) => frame == null ? placeholder : logo,
      ),
    );
  }
}
