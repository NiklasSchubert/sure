import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/api_config.dart';
import 'account_settings.dart';
import 'merchant_logo.dart';

/// The picture of the signed-in user, or the first letter of the name.
class UserAvatar extends StatelessWidget {
  static const _size = 72.0;

  final UserSettings user;

  /// For tests.
  final http.Client? client;

  const UserAvatar({super.key, required this.user, this.client});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final pictureId = user.pictureId;
    final initial = CircleAvatar(
      radius: _size / 2,
      backgroundColor: colors.primary,
      child: ExcludeSemantics(
        child: Text(
          user.displayName.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: 28, color: colors.onPrimary, fontWeight: FontWeight.bold),
        ),
      ),
    );
    if (pictureId == null) return initial;

    return ClipOval(
      child: SizedBox.square(
        dimension: _size,
        child: Image(
          image: MerchantLogoImage.uploaded(
            Uri.parse('${ApiConfig.baseUrl}/api/v1/users/me/picture')
                .replace(queryParameters: {'v': pictureId}),
            loadAccessToken: () async =>
                context.mounted ? await context.read<AuthProvider>().getValidAccessToken() : null,
            client: client,
          ),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, __, ___) => initial,
          frameBuilder: (_, picture, frame, __) => frame == null ? initial : picture,
        ),
      ),
    );
  }
}
