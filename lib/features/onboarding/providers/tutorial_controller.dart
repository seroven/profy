import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/providers/settings_providers.dart';
import '../models/tutorial_step.dart';
import '../services/onboarding_service.dart';

final onboardingServiceProvider = FutureProvider<OnboardingService>((
  ref,
) async {
  final prefs = await ref.watch(sharedPreferencesProvider.future);
  return OnboardingService(prefs);
});

class TutorialState {
  const TutorialState({this.step, this.ready = false, this.completed = true});

  /// Paso visible; null si el tutorial no está en curso.
  final TutorialStep? step;

  /// La pantalla avisa que el paso actual ya se puede confirmar
  /// (p. ej. el campo Cliente ya tiene texto).
  final bool ready;

  /// El usuario ya lo terminó u omitió. Empieza en true para no arrancar
  /// nunca antes de saber qué dice el almacenamiento.
  final bool completed;

  bool get isActive => step != null;
}

final tutorialProvider = NotifierProvider<TutorialController, TutorialState>(
  TutorialController.new,
);

/// Fuente única de verdad del tutorial: en qué paso está y cómo avanza.
///
/// Las pantallas no conocen el flujo; solo avisan lo que el usuario hizo con
/// [notify]. El paso actual decide si ese evento lo completa.
class TutorialController extends Notifier<TutorialState> {
  static const _autoStartDelay = Duration(milliseconds: 900);

  @override
  TutorialState build() {
    ref.listen(currentUserIdProvider, (previous, next) {
      if (next == null) {
        state = const TutorialState();
      } else if (next != previous) {
        _loadForUser(next);
      }
    });

    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      Future.microtask(() => _loadForUser(userId));
    }
    return const TutorialState();
  }

  Future<void> _loadForUser(int userId) async {
    final service = await ref.read(onboardingServiceProvider.future);
    final done = await service.isDone(userId);
    if (ref.read(currentUserIdProvider) != userId) return;
    state = TutorialState(completed: done);
    if (done) return;

    // Deja que el shell termine de pintar antes de tapar la pantalla.
    await Future<void>.delayed(_autoStartDelay);
    if (ref.read(currentUserIdProvider) != userId) return;
    if (state.completed || state.isActive) return;
    _show(TutorialStep.welcome);
  }

  void _show(TutorialStep step) {
    state = TutorialState(step: step, completed: state.completed);
    final route = step.route;
    if (route != null) ref.read(routerProvider).go(route);
  }

  /// Botón principal de la tarjeta.
  void confirm() {
    final step = state.step;
    if (step == null) return;
    if (step.needsReady && !state.ready) return;
    _advance();
  }

  /// Botón secundario ("Ahora no", "Saltar este paso").
  void skipStep() {
    switch (state.step) {
      case TutorialStep.welcome:
        finish();
      case TutorialStep.profile:
        _show(TutorialStep.newProforma);
      default:
        break;
    }
  }

  /// Vuelve a un paso anterior (el usuario cerró un menú, por ejemplo).
  void fallBack() {
    final target = state.step?.fallbackStep;
    if (target != null) _show(target);
  }

  /// El usuario hizo algo en la app; si completa el paso actual, avanza.
  void notify(TutorialEvent event) {
    final step = state.step;
    if (step == null || step.advanceOn != event) return;
    _advance();
  }

  /// Una pantalla informa si el paso actual ya se puede confirmar.
  void setReady(bool ready) {
    if (state.step?.needsReady != true || state.ready == ready) return;
    state = TutorialState(
      step: state.step,
      ready: ready,
      completed: state.completed,
    );
  }

  void _advance() {
    final step = state.step;
    if (step == null) return;
    if (step == TutorialStep.done) {
      finish();
      return;
    }
    _show(TutorialStep.values[step.index + 1]);
  }

  /// Cierra el tutorial y lo marca como visto.
  Future<void> finish() async {
    state = const TutorialState(completed: true);
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final service = await ref.read(onboardingServiceProvider.future);
    await service.markDone(userId);
  }

  /// "Ver tutorial" desde Configuración.
  Future<void> restart() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final service = await ref.read(onboardingServiceProvider.future);
    await service.reset(userId);
    state = const TutorialState(completed: false);
    _show(TutorialStep.welcome);
  }
}

/// Atajo para avisar eventos desde widgets que no son Consumer.
abstract final class TutorialEvents {
  static void notify(BuildContext context, TutorialEvent event) {
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(tutorialProvider.notifier).notify(event);
  }
}
