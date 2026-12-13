import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tutorial_step.dart';
import '../providers/tutorial_controller.dart';

/// Capa del tutorial. Va en `MaterialApp.builder`, por encima del Navigator,
/// así cubre también diálogos y menús inferiores.
///
/// Cómo se mantiene preciso: en cada frame mide el widget real (por su
/// GlobalKey) y mueve el recuadro hacia él. Si la pantalla se desplaza, sale
/// el teclado o hay una animación, el recuadro lo sigue.
///
/// Cómo funciona el "toca aquí": el área atenuada se arma con cuatro paneles
/// que absorben toques alrededor del objetivo. El hueco queda libre, así que
/// el toque llega al control real y no hay que simular nada.
class TutorialOverlay extends ConsumerStatefulWidget {
  const TutorialOverlay({super.key});

  @override
  ConsumerState<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends ConsumerState<TutorialOverlay>
    with SingleTickerProviderStateMixin {
  static const _holePadding = 6.0;
  static const _fallbackAfter = Duration(milliseconds: 1200);
  static const _giveUpAfter = Duration(seconds: 7);

  late final Ticker _ticker;

  TutorialStep? _step;
  Rect? _hole;
  bool _found = false;
  Duration? _missingSince;
  bool _giveUp = false;
  bool _scrolled = false;
  double _lastInset = 0;
  bool _confirmExit = false;
  double _pulse = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _syncStep(ref.read(tutorialProvider).step);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _syncStep(TutorialStep? step) {
    if (step == _step) return;
    _step = step;
    // `_found`/`_hole` se conservan: el recuadro se desliza al nuevo objetivo
    // en vez de parpadear entre pasos.
    _missingSince = null;
    _giveUp = false;
    _scrolled = false;
    _confirmExit = false;
    if (step == null) {
      _ticker.stop();
      _hole = null;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  Rect? _measure(GlobalKey key) {
    final object = key.currentContext?.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize) {
      return null;
    }
    if (object.size.isEmpty) return null;
    return object.localToGlobal(Offset.zero) & object.size;
  }

  void _onTick(Duration elapsed) {
    final step = _step;
    if (step == null || !mounted) return;

    final key = step.target;
    if (key == null) {
      _hole = null;
      _found = false;
    } else {
      final rect = _measure(key);
      if (rect == null) {
        _found = false;
        _missingSince ??= elapsed;
        final missing = elapsed - _missingSince!;
        if (missing > _fallbackAfter && step.fallbackStep != null) {
          ref.read(tutorialProvider.notifier).fallBack();
          return;
        }
        if (missing > const Duration(milliseconds: 600)) _hole = null;
        _giveUp = missing > _giveUpAfter;
      } else {
        _missingSince = null;
        _giveUp = false;
        _found = true;
        _hole = _hole == null ? rect : _approach(_hole!, rect);
        final inset = MediaQuery.of(context).viewInsets.bottom;
        if (inset != _lastInset) {
          // El teclado cambio el espacio util: revisa de nuevo el scroll.
          _lastInset = inset;
          _scrolled = false;
        }
        if (!_scrolled) {
          _scrolled = true;
          _ensureVisible(key, rect);
        }
      }
    }

    _pulse =
        (math.sin(elapsed.inMilliseconds / 1000 * 2 * math.pi / 1.4) + 1) / 2;
    setState(() {});
  }

  /// Suaviza el movimiento y converge exacto cuando el objetivo se detiene.
  Rect _approach(Rect from, Rect to) {
    final distance =
        (from.left - to.left).abs() +
        (from.top - to.top).abs() +
        (from.right - to.right).abs() +
        (from.bottom - to.bottom).abs();
    if (distance < 0.8) return to;
    return Rect.lerp(from, to, 0.3)!;
  }

  void _ensureVisible(GlobalKey key, Rect rect) {
    final media = MediaQuery.of(context);
    final top = media.padding.top + 8;
    final bottom = media.size.height - media.viewInsets.bottom - 8;
    final keyboard = media.viewInsets.bottom > 0;
    // Con teclado se deja sitio debajo del objetivo para la tarjeta compacta.
    final needed = keyboard ? rect.bottom + 200 : rect.bottom;
    if (rect.top >= top && needed <= bottom) return;
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: keyboard ? 0.0 : 0.3,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<TutorialStep?>(
      tutorialProvider.select((s) => s.step),
      (_, next) => _syncStep(next),
    );
    final state = ref.watch(tutorialProvider);
    final step = state.step;
    if (step == null) return const SizedBox.shrink();

    final media = MediaQuery.of(context);
    final size = media.size;
    final controller = ref.read(tutorialProvider.notifier);

    final top = media.padding.top + 8;
    final bottom =
        size.height -
        math.max(media.viewInsets.bottom, media.padding.bottom) -
        12;

    final hole = (_found && _hole != null) ? _hole : null;
    final paintedHole = hole?.inflate(_holePadding);
    final cardBelow = hole == null ? true : hole.center.dy < (top + bottom) / 2;

    // Tarjeta compacta si hay teclado o si no cabe completa ni arriba ni abajo
    // del objetivo (pantallas pequenas): asi nunca tapa lo que hay que tocar.
    const fullCardHeight = 340.0;
    final noRoom =
        step.layout == TutorialLayout.spotlight &&
        hole != null &&
        math.max(hole.top - top, bottom - hole.bottom) < fullCardHeight;
    final compact = media.viewInsets.bottom > 0 || noRoom;

    final card = _TutorialCard(
      step: step,
      ready: state.ready,
      compact: compact,
      tight:
          media.viewInsets.bottom > 0 &&
          ((bottom - top) < 420 || step == TutorialStep.fillItem),
      confirmExit: _confirmExit,
      pulse: _pulse,
      arrow: step.layout == TutorialLayout.spotlight && hole != null
          ? _ArrowSpec(
              pointsUp: cardBelow,
              alignX: (hole.center.dx / size.width * 2 - 1).clamp(-0.85, 0.85),
            )
          : null,
      onConfirm: () {
        FocusManager.instance.primaryFocus?.unfocus();
        controller.confirm();
      },
      onSkipStep: controller.skipStep,
      onClose: () => setState(() => _confirmExit = true),
      onStay: () => setState(() => _confirmExit = false),
      onExit: controller.finish,
    );

    final children = <Widget>[];

    switch (step.layout) {
      case TutorialLayout.centered:
        children
          ..add(const _Dim(opacity: 0.7))
          ..add(const _Absorber());
      case TutorialLayout.dock:
        break;
      case TutorialLayout.spotlight:
        if (paintedHole == null) {
          // Objetivo todavía no visible (animación, navegación): bloquea sin
          // dibujar nada para que no haya toques ni parpadeos.
          children.add(const _Absorber());
          if (_giveUp) children.add(const _Dim(opacity: 0.7));
        } else {
          children
            ..add(
              IgnorePointer(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _SpotlightPainter(
                    hole: paintedHole,
                    pulse: _pulse,
                    dim: Colors.black.withValues(alpha: 0.74),
                  ),
                ),
              ),
            )
            ..addAll(_absorbersAround(hole!.inflate(2), size));
        }
    }

    if (step.layout == TutorialLayout.spotlight && paintedHole == null) {
      if (_giveUp) {
        children.add(
          CustomSingleChildLayout(
            delegate: _CardLayout(
              layout: TutorialLayout.centered,
              hole: null,
              below: true,
              top: top,
              bottom: bottom,
            ),
            child: _EscapeCard(onExit: controller.finish),
          ),
        );
      }
    } else {
      children.add(
        CustomSingleChildLayout(
          delegate: _CardLayout(
            layout: step.layout,
            hole: paintedHole,
            below: cardBelow,
            top: top,
            bottom: bottom,
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.06),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.center,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(
              key: ValueKey('${step.name}-$_confirmExit'),
              child: card,
            ),
          ),
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: Stack(fit: StackFit.expand, children: children),
    );
  }

  List<Widget> _absorbersAround(Rect hole, Size size) {
    Rect clamp(double l, double t, double r, double b) =>
        Rect.fromLTRB(l, t, math.max(l, r), math.max(t, b));
    final regions = [
      clamp(0, 0, size.width, hole.top),
      clamp(0, hole.bottom, size.width, size.height),
      clamp(0, hole.top, hole.left, hole.bottom),
      clamp(hole.right, hole.top, size.width, hole.bottom),
    ];
    return [
      for (final r in regions)
        if (r.width > 0 && r.height > 0)
          Positioned.fromRect(rect: r, child: const _Absorber()),
    ];
  }
}

class _Absorber extends StatelessWidget {
  const _Absorber();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: const SizedBox.expand(),
    );
  }
}

class _Dim extends StatelessWidget {
  const _Dim({required this.opacity});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: opacity),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter({
    required this.hole,
    required this.pulse,
    required this.dim,
  });

  final Rect hole;
  final double pulse;
  final Color dim;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final cut = Path()
      ..addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(16)));
    canvas.drawPath(
      Path.combine(PathOperation.difference, full, cut),
      Paint()..color = dim,
    );

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: 0.95 - 0.5 * pulse);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        hole.inflate(2 + pulse * 5),
        Radius.circular(18 + pulse * 5),
      ),
      ring,
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole || old.pulse != pulse || old.dim != dim;
}

class _CardLayout extends SingleChildLayoutDelegate {
  const _CardLayout({
    required this.layout,
    required this.hole,
    required this.below,
    required this.top,
    required this.bottom,
  });

  final TutorialLayout layout;
  final Rect? hole;
  final bool below;
  final double top;
  final double bottom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: math.min(constraints.maxWidth - 32, 520),
      maxHeight: math.max(0, bottom - top),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (size.width - childSize.width) / 2;
    final h = hole;
    final y = switch (layout) {
      TutorialLayout.centered => (top + bottom - childSize.height) / 2,
      TutorialLayout.dock => bottom - childSize.height,
      TutorialLayout.spotlight =>
        h == null
            ? bottom - childSize.height
            : _spotlightY(h, childSize.height),
    };
    final maxY = math.max(top, bottom - childSize.height);
    return Offset(x, y.clamp(top, maxY));
  }

  /// Prefiere el lado indicado; si no cabe, prueba el otro para no tapar el
  /// objetivo (p. ej. con el teclado abierto).
  double _spotlightY(Rect h, double height) {
    final belowY = h.bottom + 2;
    final aboveY = h.top - height - 2;
    final fitsBelow = belowY + height <= bottom;
    final fitsAbove = aboveY >= top;
    if (below) return fitsBelow || !fitsAbove ? belowY : aboveY;
    return fitsAbove || !fitsBelow ? aboveY : belowY;
  }

  @override
  bool shouldRelayout(_CardLayout old) =>
      old.layout != layout ||
      old.hole != hole ||
      old.below != below ||
      old.top != top ||
      old.bottom != bottom;
}

class _ArrowSpec {
  const _ArrowSpec({required this.pointsUp, required this.alignX});

  final bool pointsUp;
  final double alignX;
}

class _TutorialCard extends StatelessWidget {
  const _TutorialCard({
    required this.step,
    required this.ready,
    required this.compact,
    required this.tight,
    required this.confirmExit,
    required this.pulse,
    required this.arrow,
    required this.onConfirm,
    required this.onSkipStep,
    required this.onClose,
    required this.onStay,
    required this.onExit,
  });

  final TutorialStep step;
  final bool ready;
  final bool compact;
  final bool tight;
  final bool confirmExit;
  final double pulse;
  final _ArrowSpec? arrow;
  final VoidCallback onConfirm;
  final VoidCallback onSkipStep;
  final VoidCallback onClose;
  final VoidCallback onStay;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final body = Material(
      color: scheme.surfaceContainerHigh,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: confirmExit ? _exitContent(context) : _content(context),
      ),
    );

    final a = arrow;
    if (a == null) return body;

    final bounce = (a.pointsUp ? -1 : 1) * pulse * 6;
    final arrowWidget = Align(
      alignment: Alignment(a.alignX, 0),
      child: Transform.translate(
        offset: Offset(0, bounce),
        child: Icon(
          a.pointsUp
              ? Icons.arrow_drop_up_rounded
              : Icons.arrow_drop_down_rounded,
          size: 44,
          color: Colors.white,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: a.pointsUp ? [arrowWidget, body] : [body, arrowWidget],
    );
  }

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final centered = step.layout == TutorialLayout.centered;

    final badge = Container(
      width: centered ? 68 : 46,
      height: centered ? 68 : 46,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(
        step.icon,
        size: centered ? 34 : 24,
        color: scheme.onPrimaryContainer,
      ),
    );

    final counter = step.isCounted
        ? Text(
            'PASO ${step.number} DE ${TutorialStep.countedTotal}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          )
        : null;

    final title = Text(
      step.title,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w800,
        height: 1.15,
      ),
    );

    final text = Text(
      step.body,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: theme.textTheme.bodyLarge?.copyWith(
        height: 1.4,
        color: scheme.onSurface.withValues(alpha: 0.86),
      ),
    );

    final header = centered
        ? Column(children: [badge, const SizedBox(height: 14), title])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              badge,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [?counter, title],
                ),
              ),
            ],
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (step.isCounted && !compact) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: step.number / TutorialStep.countedTotal,
              minHeight: 6,
              backgroundColor: scheme.onSurface.withValues(alpha: 0.1),
            ),
          ),
        ],
        if (!tight) ...[SizedBox(height: compact ? 8 : 14), text],
        SizedBox(height: compact ? 10 : 16),
        if (step.primaryLabel != null)
          ..._buttons(context)
        else
          _tapHint(context),
        if (!centered && !compact)
          TextButton.icon(
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('Omitir tutorial'),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              foregroundColor: scheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
      ],
    );
  }

  List<Widget> _buttons(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = !step.needsReady || ready;

    return [
      if (step.needsReady && !ready && step.readyHint != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.edit_outlined,
                size: 18,
                color: scheme.onSurface.withValues(alpha: 0.6),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  step.readyHint!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ],
          ),
        ),
      FilledButton(
        onPressed: enabled ? onConfirm : null,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Text(step.primaryLabel!),
      ),
      if (step.skipLabel != null)
        TextButton(
          onPressed: onSkipStep,
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            foregroundColor: scheme.onSurface.withValues(alpha: 0.7),
          ),
          child: Text(step.skipLabel!),
        ),
    ];
  }

  Widget _tapHint(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.touch_app_rounded, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Toca lo que está resaltado',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _exitContent(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '¿Salir del tutorial?',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Puedes volver a verlo cuando quieras en Configuración → Ayuda.',
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onStay,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text('Seguir'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: onExit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text('Salir'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Salida de emergencia si el objetivo nunca aparece: el usuario nunca debe
/// quedar atrapado detrás de la capa.
class _EscapeCard extends StatelessWidget {
  const _EscapeCard({required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 10,
      borderRadius: BorderRadius.circular(26),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Algo no salió como esperábamos',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Cierra el tutorial y vuelve a verlo desde '
              'Configuración → Ayuda.',
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onExit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('Cerrar tutorial'),
            ),
          ],
        ),
      ),
    );
  }
}
