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
    this.nextLabel,
    super.key,
  });

  final GlobalKey showcaseKey;
  final String title;
  final String description;
  final Widget child;
  final TooltipPosition? tooltipPosition;

  /// Si se indica, reemplaza el texto del botón “Siguiente” en este paso.
  final String? nextLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Showcase(
      key: showcaseKey,
      title: title,
      description: description,
      tooltipPosition: tooltipPosition,
      // Deja usar el control resaltado (escribir, tocar botones).
      // Solo se avanza con Omitir / Siguiente del tooltip.
      disableDefaultTargetGestures: true,
      disableBarrierInteraction: true,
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
      tooltipActions: nextLabel == null
          ? null
          : [
              const TooltipActionButton(
                type: TooltipDefaultActionType.skip,
                name: 'Omitir',
              ),
              TooltipActionButton(
                type: TooltipDefaultActionType.next,
                name: nextLabel,
              ),
            ],
      child: child,
    );
  }
}
