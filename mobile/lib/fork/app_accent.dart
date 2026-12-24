import 'package:flutter/painting.dart';

/// The accent colors to choose from. The name is what gets stored.
enum AppAccent {
  green(Color(0xFF43A047)),
  teal(Color(0xFF00897B)),
  blue(Color(0xFF1E88E5)),
  indigo(Color(0xFF3F51B5)),
  purple(Color(0xFF8E24AA)),
  pink(Color(0xFFD81B60)),
  red(Color(0xFFE53935)),
  orange(Color(0xFFFB8C00)),
  yellow(Color(0xFFFDD835));

  static const standard = AppAccent.blue;

  final Color color;

  const AppAccent(this.color);

  static AppAccent named(String? name) => values.asNameMap()[name] ?? standard;
}
