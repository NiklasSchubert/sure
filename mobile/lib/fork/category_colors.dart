import 'package:flutter/material.dart';

const _whiteOverPastel = 0.55;
const _blackOverPastel = 0.35;
const _readableContrast = 4.5;
const _visibleContrast = 3.0;
const _toneSteps = 10;

/// The fill of category tiles and of larger blocks in the category's colour.
Color categoryPastel(Color categoryColor, Brightness brightness) {
  final veil = brightness == Brightness.dark
      ? Colors.black.withValues(alpha: _blackOverPastel)
      : Colors.white.withValues(alpha: _whiteOverPastel);
  return Color.alphaBlend(veil, categoryColor);
}

/// The category's colour, shifted until text in it is readable on
/// [categoryPastel].
Color categoryTone(Color categoryColor, Brightness brightness) {
  final pastel = categoryPastel(categoryColor, brightness);
  final extreme = textColorOn(pastel);

  return Iterable.generate(_toneSteps, (step) => step / _toneSteps)
      .map((share) => Color.lerp(categoryColor, extreme, share) ?? extreme)
      .firstWhere((tone) => isReadableOn(pastel, tone), orElse: () => extreme);
}

/// Black or white, whichever is readable on [fill]. A light category colour
/// stays too light for white text even in dark mode.
Color textColorOn(Color fill) => isReadableOn(fill, Colors.white) ? Colors.white : Colors.black;

bool isReadableOn(Color fill, Color text) => contrastRatio(text, fill) >= _readableContrast;

/// Whether a [shape], which needs less contrast than text, stands out from [fill].
bool isVisibleOn(Color fill, Color shape) => contrastRatio(shape, fill) >= _visibleContrast;

/// The WCAG contrast ratio, from 1 to 21.
double contrastRatio(Color a, Color b) {
  final luminances = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (luminances.last + 0.05) / (luminances.first + 0.05);
}
