import 'package:flutter/material.dart';

/// Superficie sólida reutilizable (antes glass/acrílico).
///
/// Mantiene la API previa (`blur`, `opacity`, `tint`) para no romper call sites;
/// el blur ya no se aplica.
class AcrylicSurface extends StatelessWidget {
  const AcrylicSurface({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.blur = 22,
    this.tint,
    this.borderColor,
    this.opacity,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final BorderRadius borderRadius;

  /// Ignorado: se conserva por compatibilidad.
  final double blur;
  final Color? tint;
  final Color? borderColor;
  final double? opacity;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;

    final base = isDark
        ? colorScheme.surfaceContainerHigh
        : colorScheme.surfaceContainerLow;

    final tintStrength = opacity == null
        ? (isDark ? 0.22 : 0.14)
        : opacity!.clamp(0.08, 0.40);
    final fill = tint == null
        ? base
        : Color.alphaBlend(
            tint!.withValues(alpha: tintStrength),
            base,
          );

    final edge = borderColor ??
        colorScheme.outline.withValues(alpha: isDark ? 0.35 : 0.18);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(color: edge, width: 1),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: padding == null
            ? child
            : Padding(padding: padding!, child: child),
      ),
    );
  }
}
