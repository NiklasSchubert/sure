import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/brand_logo.dart';
import 'package:sure_mobile/fork/managed_merchant.dart';

void main() {
  final json = jsonDecode(File(BrandLogos.asset).readAsStringSync()) as Map<String, dynamic>;
  final brands = BrandLogos.fromJson(json);

  ManagedMerchant merchant({String name = 'Some shop', String? website}) =>
      ManagedMerchant(id: 'shop', name: name, websiteUrl: website);

  test('finds a brand by the website, including its subdomains', () {
    const expected = {
      'https://www.netflix.com/de/': 'netflix',
      ' Kundenservice.eBay.de ': 'ebay',
      'music.apple.com': 'applemusic',
      'support.apple.com': 'apple',
      'notnetflix.com': null,
      'netflix.com.shop.example': null,
    };
    for (final MapEntry(key: website, value: brand) in expected.entries) {
      expect(brands.findBrand(merchant(website: website)), brand, reason: website);
    }
  });

  test('finds a brand by its exact name in any spelling', () {
    const expected = {
      'NETFLIX.COM': 'netflix',
      'ＮＥＴＦＬＩＸ': 'netflix',
      'ﾈｯﾄﾌﾘｯｸｽ': 'netflix',
      "McDonald's": 'mcdonalds',
      'マクドナルド': 'mcdonalds',
      'ﾏｸﾄﾞﾅﾙﾄﾞ': 'mcdonalds',
      'H & M': 'handm',
      '1&1': '1and1',
      'ALDI SÜD': 'aldisud',
      'Netflix Party': null,
      '11': null,
      '': null,
    };
    for (final MapEntry(key: name, value: brand) in expected.entries) {
      expect(brands.findBrand(merchant(name: name)), brand, reason: name);
    }
  });

  test('widens every half-width letter as NFKC does', () {
    expect(normalizeBrandName('ｦｧｨｩｪｫｬｭｮｯｰｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ'),
        'ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン');
    expect(normalizeBrandName('ｶﾞｷﾞｸﾞｹﾞｺﾞｻﾞｼﾞｽﾞｾﾞｿﾞﾀﾞﾁﾞﾂﾞﾃﾞﾄﾞﾊﾞﾋﾞﾌﾞﾍﾞﾎﾞﾊﾟﾋﾟﾌﾟﾍﾟﾎﾟｳﾞ'),
        'ガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポヴ');
  });

  test('a website outranks the name', () {
    expect(brands.findBrand(merchant(name: 'Target', website: 'target.com.au')), isNull);
    expect(brands.findBrand(merchant(name: 'Target', website: 'netflix.com')), 'netflix');
  });

  testWidgets('draws the logo on the color of the brand', (tester) async {
    final key = GlobalKey();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: SvgPicture.string(
              brands.svgFor(merchant(name: 'Netflix'))!,
              width: 44,
              height: 44,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      List<int> pixel(int x, int y) =>
          [for (var channel = 0; channel < 3; channel++) pixels.getUint8((y * 44 + x) * 4 + channel)];

      final background = int.parse('E50914', radix: 16);
      expect(pixel(2, 2), [background >> 16, background >> 8 & 0xFF, background & 0xFF]);
      expect(pixel(17, 22), [255, 255, 255]);
    });
  });
}
