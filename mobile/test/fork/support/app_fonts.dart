import 'dart:io';

import 'package:flutter/services.dart';

/// Without the app's own font every letter is a square, and all texts overflow.
Future<void> loadAppFonts() async {
  final fonts = {
    'Geist': ['Regular', 'Medium', 'SemiBold', 'Bold'].map((weight) => 'Geist-$weight'),
    'Geist Mono': ['GeistMono-Regular'],
  };
  for (final MapEntry(key: family, value: files) in fonts.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}
