import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/api_config.dart';
import 'category_avatar.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'session.dart';

typedef AccessTokenLoader = Future<String?> Function();

class _FailedLogos implements LocalData {
  final retryAt = <Uri, DateTime>{};

  @override
  void clear() => retryAt.clear();
}

/// The logo of a merchant or an account. An uploaded one comes from the user's
/// own server and needs the access token; no other host ever gets it.
class MerchantLogoImage extends ImageProvider<MerchantLogoImage> {
  static const _timeout = Duration(seconds: 30);
  static final _sharedClient = http.Client();

  // A server that answers without a logo will hardly have one soon, but an
  // outage may be over any moment
  static const _retryAfterRefusal = Duration(minutes: 10);
  static const _retryAfterOutage = Duration(seconds: 30);

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  final Uri uri;
  final bool isUploaded;
  final AccessTokenLoader _loadAccessToken;
  final http.Client? _client;

  const MerchantLogoImage._(this.uri, this._loadAccessToken, this._client, {required this.isUploaded});

  /// Null when the merchant has no usable logo.
  static MerchantLogoImage? of(
    ManagedMerchant merchant, {
    required AccessTokenLoader loadAccessToken,
    http.Client? client,
  }) =>
      _from(
        merchant.logoUrl,
        uploadPath: '/api/v1/merchants/${Uri.encodeComponent(merchant.id)}/logo',
        loadAccessToken: loadAccessToken,
        client: client,
      );

  /// Null when the account has no usable logo.
  static MerchantLogoImage? ofAccount(
    String accountId,
    String? logoUrl, {
    required AccessTokenLoader loadAccessToken,
    http.Client? client,
  }) =>
      _from(
        logoUrl,
        uploadPath: '/api/v1/accounts/${Uri.encodeComponent(accountId)}/logo',
        loadAccessToken: loadAccessToken,
        client: client,
      );

  static MerchantLogoImage? _from(
    String? logoUrl, {
    required String uploadPath,
    required AccessTokenLoader loadAccessToken,
    http.Client? client,
  }) {
    final given = Uri.tryParse(logoUrl ?? '');
    if (given == null || !(given.isScheme('https') || given.isScheme('http'))) return null;

    final isUploaded = given.path.endsWith(uploadPath);
    // Never the host from the answer: behind a proxy the server may not know its
    // own address, and the token must not go anywhere else
    final uri = isUploaded
        ? Uri.parse('${ApiConfig.baseUrl}$uploadPath').replace(query: given.query)
        : given;
    return MerchantLogoImage._(uri, loadAccessToken, client, isUploaded: isUploaded);
  }

  @override
  Future<MerchantLogoImage> obtainKey(ImageConfiguration configuration) async => this;

  @override
  ImageStreamCompleter loadImage(MerchantLogoImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1);

  Future<ui.Codec> _load(MerchantLogoImage key, ImageDecoderCallback decode) async {
    final failed = Session.current.keep(_FailedLogos.new).retryAt;
    var retryAfter = _retryAfterOutage;
    try {
      final retryAt = failed[uri];
      if (retryAt != null && clock().isBefore(retryAt)) {
        throw http.ClientException('Failed a moment ago', uri);
      }
      failed.remove(uri);

      final response = await _request().timeout(_timeout);
      final isTemporary = response.statusCode == 401 || response.statusCode >= 500;
      if (!isTemporary) retryAfter = _retryAfterRefusal;
      if (response.statusCode != 200) throw http.ClientException('No logo', uri);
      return await decode(await ui.ImmutableBuffer.fromUint8List(response.bodyBytes));
    } catch (_) {
      failed.putIfAbsent(uri, () => clock().add(retryAfter));
      // The image cache would remember the failure for good
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  Future<http.Response> _request() async {
    final client = _client ?? _sharedClient;
    if (!isUploaded) return client.get(uri);

    final token = await _loadAccessToken();
    if (token == null) throw http.ClientException('Signed out', uri);

    // A redirect would take the credentials along to another host
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll(ApiConfig.getAuthHeaders(token))
      ..headers['Accept'] = 'image/webp';
    return http.Response.fromStream(await client.send(request));
  }

  @override
  bool operator ==(Object other) => other is MerchantLogoImage && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;
}

/// The logo, or [placeholder] while there is none, it loads or it cannot be
/// loaded.
class _Logo extends StatelessWidget {
  final ManagedMerchant merchant;
  final Widget placeholder;
  final Widget Function(Widget logo) decorate;
  final http.Client? client;

  const _Logo({
    required this.merchant,
    required this.placeholder,
    required this.decorate,
    this.client,
  });

  @override
  Widget build(BuildContext context) {
    final image = MerchantLogoImage.of(
      merchant,
      client: client,
      loadAccessToken: () async =>
          context.mounted ? await context.read<AuthProvider>().getValidAccessToken() : null,
    );
    if (image == null) return placeholder;

    return Image(
      image: image,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => placeholder,
      frameBuilder: (_, logo, frame, __) => frame == null ? placeholder : decorate(logo),
    );
  }
}

/// The logo of [merchant] in a circle, or its initial.
class MerchantAvatar extends StatelessWidget {
  final ManagedMerchant merchant;
  final double size;

  /// For tests.
  final http.Client? client;

  const MerchantAvatar({super.key, required this.merchant, this.size = 36, this.client});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: _Logo(
        merchant: merchant,
        client: client,
        placeholder: _Initial(merchant: merchant, size: size),
        decorate: (logo) => ClipOval(child: SizedBox.square(dimension: size, child: logo)),
      ),
    );
  }
}

class _Initial extends StatelessWidget {
  final ManagedMerchant merchant;
  final double size;

  const _Initial({required this.merchant, required this.size});

  @override
  Widget build(BuildContext context) {
    final color = parseHexColor(merchant.color) ?? Theme.of(context).colorScheme.outline;
    final name = merchant.name.trim();
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.18), shape: BoxShape.circle),
      child: ExcludeSemantics(
        child: Text(
          initial,
          textScaler: TextScaler.noScaling,
          style: TextStyle(color: color, fontSize: size * 0.45, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// Puts the logo of the merchant on the corner of [child] once it has loaded.
class MerchantLogoBadge extends StatelessWidget {
  static const _size = 20.0;
  static const _overhang = 4.0;
  static const _border = 1.5;

  final String? merchantId;
  final Widget child;
  final MerchantCache? cache;

  /// For tests.
  final http.Client? client;

  const MerchantLogoBadge({
    super.key,
    required this.merchantId,
    required this.child,
    this.cache,
    this.client,
  });

  @override
  Widget build(BuildContext context) {
    final merchants = cache ?? MerchantCache.instance;
    return ListenableBuilder(
      listenable: merchants,
      child: child,
      builder: (context, child) {
        final merchant = merchants.find(merchantId);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            child!,
            if (merchant != null)
              Positioned(
                right: -_overhang,
                bottom: -_overhang,
                child: _Logo(
                  merchant: merchant,
                  client: client,
                  placeholder: const SizedBox.shrink(),
                  decorate: (logo) => _onBackground(context, logo),
                ),
              ),
          ],
        );
      },
    );
  }

  static Widget _onBackground(BuildContext context, Widget logo) {
    return Container(
      width: _size,
      height: _size,
      padding: const EdgeInsets.all(_border),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        shape: BoxShape.circle,
      ),
      child: ClipOval(child: logo),
    );
  }
}
