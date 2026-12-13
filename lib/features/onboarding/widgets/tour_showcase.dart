import 'package:flutter/material.dart';
import 'package:showcaseview/showcaseview.dart';

/// Showcase con tipografía/colores del tema de la app.
class TourShowcase extends StatelessWidget {
  const TourShowcase({
    required this.showcaseKey,
    required this.title,
    required this.description,
    required this.child,
    this.tooltipPosition,
    super.key,
  });

  final GlobalKey showcaseKey;
  final String title;
  final String description;
  final Widget child;
  final TooltipPosition? tooltipPosition;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Showcase(
      key: showcaseKey,
      title: title,
      description: description,
      tooltipPosition: tooltipPosition,
      tooltipBackgroundColor: scheme.surfaceContainerHigh,
      textColor: scheme.onSurface,
      titleTextStyle: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
      descTextStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: scheme.onSurface.withValues(alpha: 0.78),
          ),
      targetBorderRadius: BorderRadius.circular(14),
      targetShapeBorder: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      overlayColor: Colors.black,
      overlayOpacity: 0.62,
      child: child,
    );
  }
}
