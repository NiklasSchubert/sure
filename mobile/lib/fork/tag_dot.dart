import 'package:flutter/material.dart';

import 'category_avatar.dart';

class TagDot extends StatelessWidget {
  final String? color;
  final double radius;

  const TagDot({super.key, required this.color, this.radius = 8});

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: parseHexColor(color) ?? Theme.of(context).colorScheme.outline,
    );
  }
}
