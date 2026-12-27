import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/api_config.dart';
import 'brand_logo.dart';
import 'category_avatar.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'merchant_logo_files.dart';
import 'session.dart';

typedef AccessTokenLoader = Future<String?> Function();

class _FailedLogos implements LocalData {
  final retryAt = <Uri, DateTime>{};

  @override
  void clear() => retryAt.clear();
}

/// Requests for logos of the user's own server. An API key can be limited to 100
/// requests an hour for the whole app, so logos leave it some of them.
class _LogoRequests implements LocalData {
  static const _keptRequests = 50;

  static _LogoRequests get instance => Session.current.keep(_LogoRequests.new);

  final _session = Session.current;
  DateTime? _pausedUntil;
  Future<void> _previous = Future.value();

  @override
  void clear() => _pausedUntil = null;

  /// With an API key one after the other, as only an answer tells how many
  /// requests are left.
  Future<http.Response> send(Uri uri, Future<http.Response> Function() request) {
    if (!ApiConfig.isApiKeyAuth) return request();

    final answer = _previous.then((_) => _sendUnlessPaused(uri, request));
    _previous = answer.then((_) {}, onError: (_) {});
    return answer;
  }

  Future<http.Response> _sendUnlessPaused(
    Uri uri,
    Future<http.Response> Function() request,
  ) async {
    final pausedUntil = _pausedUntil;
    final isPaused = pausedUntil != null && MerchantLogoImage.clock().isBefore(pausedUntil);
    if (isPaused || _session.isOver) throw http.ClientException('No request for a logo now', uri);

    final response = await request();
    final left = int.tryParse(response.headers['x-ratelimit-remaining'] ?? '');
    if (left != null && left <= _keptRequests) {
      final secondsLeft = int.tryParse(response.headers['x-ratelimit-reset'] ?? '') ?? 3600;
      _pausedUntil = MerchantLogoImage.clock().add(Duration(seconds: secondsLeft));
    }
    return response;
  }
}

/// The server answered, but not with a logo.
class _LogoRefused implements Exception {
  const _LogoRefused();
}

/// The logo of a merchant or an account from the net. An uploaded one, or one
/// the user's own server stored, comes from there and needs the access token; no
/// other host ever gets it. Of those, the ones of merchants are kept on the
/// phone: Brandfetch does not allow that for its logos.
class MerchantLogoImage extends ImageProvider<MerchantLogoImage> {
  static const _timeout = Duration(seconds: 30);
  static final _sharedClient = http.Client();

  // A server that answers without a logo will hardly have one soon, but an
  // outage may be over any moment
  static const _retryAfterRefusal = Duration(minutes: 10);
  static const _retryAfterOutage = Duration(seconds: 30);

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  // Where the server points to when it knows no better logo
  static const _generatedLogoHost = 'cdn.brandfetch.io';

  final Uri uri;
  final bool isFromServer;
  final bool _isMerchantLogo;
  final AccessTokenLoader _loadAccessToken;
  final http.Client? _client;

  const MerchantLogoImage._(
    this.uri,
    this._loadAccessToken,
    this._client, {
    required this.isFromServer,
    required bool isMerchantLogo,
  }) : _isMerchantLogo = isMerchantLogo;

  /// Any picture of the user's own server, not kept on the phone. [uri] must be
  /// on it, as it gets the access token, and has to change with the picture.
  const MerchantLogoImage.uploaded(
    this.uri, {
    required AccessTokenLoader loadAccessToken,
    http.Client? client,
  })  : _loadAccessToken = loadAccessToken,
        _client = client,
        isFromServer = true,
        _isMerchantLogo = false;

  /// Null when the merchant has no usable logo.
  static MerchantLogoImage? of(
    ManagedMerchant merchant, {
    required AccessTokenLoader loadAccessToken,
    http.Client? client,
  }) =>
      _from(
        merchant.logoUrl,
        ownPath: '/api/v1/merchants/${Uri.encodeComponent(merchant.id)}/logo',
        isMerchantLogo: true,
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
        ownPath: '/api/v1/accounts/${Uri.encodeComponent(accountId)}/logo',
        isMerchantLogo: false,
        loadAccessToken: loadAccessToken,
        client: client,
      );

  static MerchantLogoImage? _from(
    String? logoUrl, {
    required String ownPath,
    required bool isMerchantLogo,
    required AccessTokenLoader loadAccessToken,
    http.Client? client,
  }) {
    final given = Uri.tryParse(logoUrl ?? '');
    if (given == null || !(given.isScheme('https') || given.isScheme('http'))) return null;

    final isFromServer = given.path.endsWith(ownPath);
    // Never the host from the answer: behind a proxy the server may not know its
    // own address, and the token must not go anywhere else
    final uri = isFromServer
        ? Uri.parse('${ApiConfig.baseUrl}$ownPath').replace(query: given.query)
        : given;
    return MerchantLogoImage._(
      uri,
      loadAccessToken,
      client,
      isFromServer: isFromServer,
      isMerchantLogo: isMerchantLogo,
    );
  }

  bool get isGenerated => uri.host == _generatedLogoHost;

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

      final isKept = isFromServer && _isMerchantLogo;
      final logo = isKept
          ? await MerchantLogoFiles.instance.load(uri, _download)
          : await _download();
      retryAfter = _retryAfterRefusal;
      return await decode(await ui.ImmutableBuffer.fromUint8List(logo));
    } catch (e) {
      if (e is _LogoRefused) retryAfter = _retryAfterRefusal;
      failed.putIfAbsent(uri, () => clock().add(retryAfter));
      // The image cache would remember the failure for good
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  Future<Uint8List> _download() async {
    Future<http.Response> request() => _request().timeout(_timeout);
    final response =
        isFromServer ? await _LogoRequests.instance.send(uri, request) : await request();
    if (response.statusCode == 200) return response.bodyBytes;

    final isTemporary = const {401, 429}.contains(response.statusCode) || response.statusCode >= 500;
    throw isTemporary ? http.ClientException('No logo now', uri) : const _LogoRefused();
  }

  Future<http.Response> _request() async {
    final client = _client ?? _sharedClient;
    if (!isFromServer) return client.get(uri);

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

/// Has all logos the user's server delivers for [merchants] on the phone, and
/// no others. Stops when the server cannot be reached or the phone has no room
/// for more, for the next time.
Future<void> storeMerchantLogos(
  List<ManagedMerchant> merchants, {
  required String accessToken,
  http.Client? client,
}) async {
  final files = MerchantLogoFiles.instance;
  final filling = files.filling;
  final images = [
    for (final merchant in merchants)
      if (MerchantLogoImage.of(merchant, loadAccessToken: () async => accessToken, client: client)
          case final image? when image.isFromServer)
        image,
  ];

  if (!await files.keepOnly({for (final image in images) image.uri})) return;

  for (final image in images) {
    if (await files.has(image.uri)) continue;
    if (filling == null || filling != files.filling) return;
    try {
      await files.load(image.uri, image._download);
      if (!await files.has(image.uri)) return;
    } on _LogoRefused {
      continue;
    } catch (_) {
      return;
    }
  }
}

/// The logo, else the one of its brand that ships with the app, or [placeholder]
/// while there is neither.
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
    return FutureBuilder(
      future: BrandLogos.load(),
      initialData: BrandLogos.loaded,
      builder: (context, brands) => _build(image, brands.data),
    );
  }

  Widget _build(MerchantLogoImage? image, BrandLogos? brands) {
    final brandSvg = brands?.svgFor(merchant);
    final fallback = brandSvg == null
        ? placeholder
        : decorate(SvgPicture.string(brandSvg, excludeFromSemantics: true));
    final mayHaveBrandLogo = brands == null || brandSvg != null;
    if (image == null || (image.isGenerated && mayHaveBrandLogo)) return fallback;

    return Image(
      image: image,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => fallback,
      frameBuilder: (_, logo, frame, __) => frame == null ? fallback : decorate(logo),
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
