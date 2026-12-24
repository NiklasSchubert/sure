import 'dart:math';
import 'dart:ui';

/// By WCAG, from 1 to 21.
double contrast(Color one, Color other) {
  final luminances = [one.computeLuminance(), other.computeLuminance()];
  return (luminances.reduce(max) + 0.05) / (luminances.reduce(min) + 0.05);
}

/// The least at which one surface stands out from another.
const visibleSurface = 1.08;
