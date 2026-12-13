import 'package:flutter/material.dart';

/// Fondo simple para auth (sin blur ni orbes).
class AuthBackground extends StatelessWidget {
  const AuthBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colorScheme.surface,
            Color.lerp(
                  colorScheme.surface,
                  colorScheme.primary,
                  isDark ? 0.12 : 0.06,
                ) ??
                colorScheme.surface,
            colorScheme.surface,
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: child,
    );
  }
}
