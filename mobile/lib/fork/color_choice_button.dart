import 'package:flutter/material.dart';

import 'category_avatar.dart';

/// One of the colors a form offers. The color is the button's own fill, which lies
/// behind the ink.
class ColorChoiceButton extends StatelessWidget {
  static const _size = Size.square(32);

  final String hex;
  final bool selected;
  final VoidCallback onTap;

  const ColorChoiceButton({
    super.key,
    required this.hex,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: hex,
      isSelected: selected,
      style: IconButton.styleFrom(
        fixedSize: _size,
        minimumSize: _size,
        padding: EdgeInsets.zero,
        iconSize: 18,
        backgroundColor: parseHexColor(hex),
        foregroundColor: Colors.white,
      ),
      icon: Icon(selected ? Icons.check : null),
      onPressed: onTap,
    );
  }
}
