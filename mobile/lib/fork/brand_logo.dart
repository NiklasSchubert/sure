import 'dart:convert';

import 'package:flutter/services.dart';

import 'managed_merchant.dart';

/// Logos of well-known brands that ship with the app, so that they show without
/// any request. `script/brand_logos/generate.mjs` writes them.
class BrandLogos {
  static const asset = 'assets/brand_logos.json';

  static BrandLogos? _loaded;
  static Future<BrandLogos>? _loading;

  /// Null until [load] is done.
  static BrandLogos? get loaded => _loaded;

  static Future<BrandLogos> load() => _loading ??= _load();

  final Map<String, dynamic> _domains;
  final Map<String, dynamic> _names;
  final Map<String, dynamic> _logos;

  BrandLogos.fromJson(Map<String, dynamic> json)
      : _domains = json['domains'] as Map<String, dynamic>,
        _names = json['names'] as Map<String, dynamic>,
        _logos = json['logos'] as Map<String, dynamic>;

  static Future<BrandLogos> _load() async {
    final bytes = await rootBundle.load(asset);
    final json = jsonDecode(utf8.decode(Uint8List.sublistView(bytes))) as Map<String, dynamic>;
    return _loaded = BrandLogos.fromJson(json);
  }

  /// A website tells brands of the same name apart, so the name only counts
  /// without one.
  String? findBrand(ManagedMerchant merchant) {
    final domain = _domainOf(merchant.websiteUrl);
    if (domain == null) return _names[normalizeBrandName(merchant.name)] as String?;

    final labels = domain.split('.');
    for (var first = 0; first < labels.length; first++) {
      final brand = _domains[labels.skip(first).join('.')];
      if (brand is String) return brand;
    }
    return null;
  }

  /// The logo as SVG, on the color of the brand.
  String? svgFor(ManagedMerchant merchant) {
    final logo = _logos[findBrand(merchant)];
    if (logo is! Map) return null;
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 44 44">'
        '<path fill="${logo['background']}" d="M0 0h44v44H0z"/>'
        '<g transform="translate(10 10)">'
        '<path fill="${logo['foreground']}" d="${logo['path']}"/></g></svg>';
  }

  static String? _domainOf(String? website) {
    final address = website?.trim().toLowerCase() ?? '';
    if (address.isEmpty) return null;

    final host = Uri.tryParse(address.contains('://') ? address : 'https://$address')?.host ?? '';
    final domain = host.replaceFirst(RegExp(r'^www\.'), '').replaceFirst(RegExp(r'\.$'), '');
    return domain.contains('.') ? domain : null;
  }
}

const _halfWidthKatakana = 0xFF66;
const _fullWidthKatakana = 'ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテト'
    'ナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン';
const _voicedMark = 'ﾞ';
const _halfVoicedMark = 'ﾟ';

final _voicedPair = RegExp('([カ-ト])$_voicedMark|([ハ-ホ])([$_voicedMark$_halfVoicedMark])');

/// As the server and the generator write names: letters and digits in lower
/// case, full-width for katakana and half-width for the rest.
String normalizeBrandName(String name) {
  final widened = String.fromCharCodes(name.runes.map(_usualWidth));
  // The only voiced letter that does not follow its plain one
  final joined = widened.replaceAll('ウ$_voicedMark', 'ヴ').replaceAllMapped(_voicedPair, (match) {
    final letter = (match[1] ?? match[2]!).codeUnitAt(0);
    return String.fromCharCode(letter + (match[3] == _halfVoicedMark ? 2 : 1));
  });
  return joined.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}&+]', unicode: true), '');
}

int _usualWidth(int rune) {
  final isWideAscii = rune >= 0xFF01 && rune <= 0xFF5E;
  if (isWideAscii) return rune - 0xFEE0;

  final index = rune - _halfWidthKatakana;
  final isHalfWidth = index >= 0 && index < _fullWidthKatakana.length;
  return isHalfWidth ? _fullWidthKatakana.codeUnitAt(index) : rune;
}
