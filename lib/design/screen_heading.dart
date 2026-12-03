import 'package:flutter/material.dart';

import 'mtaxi_theme.dart';

class MTaxiScreenHeading extends StatelessWidget {
  const MTaxiScreenHeading({
    super.key,
    required this.icon,
    required this.section,
    required this.title,
    this.description,
  });

  final IconData icon;
  final String section;
  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: MTaxiDesign.selected(context),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(icon, color: scheme.primary, size: 19),
        ),
      ),
      const SizedBox(height: 7),
      Text(section,
          style: TextStyle(
              color: scheme.primary,
              fontSize: 10,
              letterSpacing: 1,
              fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text(title,
          style: const TextStyle(
              fontSize: 29, height: 1.08, fontWeight: FontWeight.w700)),
      if (description != null) ...[
        const SizedBox(height: 5),
        Text(description!, style: TextStyle(color: scheme.onSurfaceVariant)),
      ],
    ]);
  }
}
