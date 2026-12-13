import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../../app/router.dart';
import '../../auth/providers/auth_provider.dart';
import '../../proformas/screens/proforma_screen.dart';
import '../../settings/screens/edit_profile_screen.dart';
import '../models/onboarding_phase.dart';
import '../onboarding_keys.dart';
import '../providers/onboarding_provider.dart';

/// Registra ShowcaseView, auto-inicia el tour y orquesta las fases entre pantallas.
class OnboardingBootstrap extends ConsumerStatefulWidget {
  const OnboardingBootstrap({super.key});

  @override
  ConsumerState<OnboardingBootstrap> createState() =>
      _OnboardingBootstrapState();
}

class _OnboardingBootstrapState extends ConsumerState<OnboardingBootstrap> {
  ShowcaseView? _showcase;
  bool _autoStartChecked = false;
  bool _handlingPhase = false;

  @override
  void initState() {
    super.initState();
    _showcase = ShowcaseView.register(
      enableAutoScroll: true,
      skipIfTargetNotPresent: true,
      // El área oscura no avanza el paso; solo Omitir / Siguiente.
      disableBarrierInteraction: true,
      blurValue: 0,
      overlayOpacity: 0.62,
      globalTooltipActionConfig: const TooltipActionConfig(
        position: TooltipActionPosition.outside,
        alignment: MainAxisAlignment.spaceBetween,
        actionGap: 8,
      ),
      globalTooltipActions: const [
        TooltipActionButton(
          type: TooltipDefaultActionType.skip,
          name: 'Omitir',
        ),
        TooltipActionButton(
          type: TooltipDefaultActionType.next,
          name: 'Siguiente',
        ),
      ],
      onFinish: _onShowcaseFinish,
      onDismiss: (_) => _onDismissed(),
    );
  }

  @override
  void dispose() {
    _showcase?.unregister();
    _showcase = null;
    super.dispose();
  }

  Future<void> _onDismissed() async {
    if (_handlingPhase) return;
    if (ref.read(onboardingProvider.notifier).consumeIgnoreDismiss()) {
      return;
    }
    await ref.read(onboardingProvider.notifier).completeTour();
  }

  Future<void> _onShowcaseFinish() async {
    if (_handlingPhase) return;
    _handlingPhase = true;
    try {
      final phase = ref.read(onboardingProvider).phase;
      switch (phase) {
        case OnboardingPhase.profile:
          // Deja al usuario llenar el perfil; al Guardar continúa el tour.
          ref.read(onboardingProvider.notifier).beginAwaitingProfileSave();
        case OnboardingPhase.list:
          // Abre el selector real (blanco / plantilla) como siguiente paso.
          ref.read(onboardingProvider.notifier).beginTemplatePicker();
          ref.read(onboardingOpenTemplatePickerTickProvider.notifier).bump();
        case OnboardingPhase.templatePicker:
          // Confirma "En blanco" en el diálogo del tour.
          ref.read(onboardingSelectTourBlankTickProvider.notifier).bump();
        case OnboardingPhase.editorIntro:
          ref
              .read(onboardingProvider.notifier)
              .requestSeedTableAndBeginTablePhase();
          final showcase = _showcase;
          if (showcase == null) return;
          for (var i = 0; i < 24; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 80));
            if (!mounted) return;
            if (showcase.isTargetRendered(OnboardingKeys.addInTable) &&
                showcase.isTargetRendered(OnboardingKeys.editorDone)) {
              break;
            }
          }
          if (!mounted) return;
          _startKeys(
            [
              OnboardingKeys.addInTable,
              OnboardingKeys.editorDone,
            ],
          );
        case OnboardingPhase.editorTable:
          await ref.read(onboardingProvider.notifier).completeTour();
        case OnboardingPhase.idle:
        case OnboardingPhase.awaitingProfileSave:
        case OnboardingPhase.creating:
        case OnboardingPhase.waitingEditor:
          break;
      }
    } finally {
      _handlingPhase = false;
    }
  }

  void _startKeys(List<GlobalKey> keys, {Duration delay = Duration.zero}) {
    final showcase = _showcase;
    if (showcase == null || !mounted) return;
    showcase.startShowCase(keys, delay: delay);
  }

  Future<void> _goToListPhase() async {
    ref.read(onboardingProvider.notifier).beginList();
    final router = ref.read(routerProvider);
    router.go(ProformaScreen.routePath);
    final showcase = _showcase;
    if (showcase == null) return;
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      if (showcase.isTargetRendered(OnboardingKeys.newProforma)) break;
    }
    if (!mounted) return;
    _startKeys(
      [OnboardingKeys.newProforma],
      delay: const Duration(milliseconds: 150),
    );
  }

  void _tryStartTemplateBlankShowcase() {
    final phase = ref.read(onboardingProvider).phase;
    if (phase != OnboardingPhase.templatePicker) return;
    final showcase = _showcase;
    if (showcase == null || showcase.isShowcaseRunning) return;

    Future<void>(() async {
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        if (!mounted) return;
        if (showcase.isTargetRendered(OnboardingKeys.templateBlank)) break;
      }
      if (!mounted) return;
      if (ref.read(onboardingProvider).phase != OnboardingPhase.templatePicker) {
        return;
      }
      _startKeys(
        [OnboardingKeys.templateBlank],
        delay: const Duration(milliseconds: 120),
      );
    });
  }

  Future<void> _startFromProfile() async {
    ref.read(onboardingProvider.notifier).beginProfile();
    final router = ref.read(routerProvider);
    router.go(EditProfileScreen.routePath);
    final showcase = _showcase;
    if (showcase == null) return;
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      if (showcase.isTargetRendered(OnboardingKeys.profileForm) &&
          showcase.isTargetRendered(OnboardingKeys.profileSave)) {
        break;
      }
    }
    if (!mounted) return;
    _startKeys(
      [
        OnboardingKeys.profileForm,
        OnboardingKeys.profileSave,
      ],
      delay: const Duration(milliseconds: 150),
    );
  }

  Future<void> _maybeAutoStart() async {
    if (_autoStartChecked) return;
    _autoStartChecked = true;
    // Espera a que el shell y prefs estén listos.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    final auth = ref.read(authProvider).valueOrNull;
    if (auth == null || !auth.isAuthenticated) {
      _autoStartChecked = false;
      return;
    }

    final should = await ref.read(onboardingProvider.notifier).shouldAutoStart();
    if (!mounted || !should) return;

    await _startFromProfile();
  }

  Future<void> _restartFromSettings() async {
    final showcase = _showcase;
    if (showcase != null && showcase.isShowcaseRunning) {
      _handlingPhase = true;
      showcase.dismiss();
      _handlingPhase = false;
    }
    await ref.read(onboardingProvider.notifier).restartTour();
    if (!mounted) return;
    await _startFromProfile();
  }

  void _tryStartEditorIntro() {
    final phase = ref.read(onboardingProvider).phase;
    if (phase != OnboardingPhase.waitingEditor) return;
    final showcase = _showcase;
    if (showcase == null || showcase.isShowcaseRunning) return;

    ref.read(onboardingProvider.notifier).beginEditorIntro();
    _startKeys(
      [
        OnboardingKeys.editorHeader,
        OnboardingKeys.addBlock,
      ],
      delay: const Duration(milliseconds: 200),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (previous, next) {
      final wasAuth = previous?.valueOrNull?.isAuthenticated ?? false;
      final isAuth = next.valueOrNull?.isAuthenticated ?? false;
      if (!wasAuth && isAuth) {
        _autoStartChecked = false;
        WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoStart());
      }
      if (wasAuth && !isAuth) {
        _autoStartChecked = false;
        if (_showcase?.isShowcaseRunning ?? false) {
          _handlingPhase = true;
          _showcase?.dismiss();
          _handlingPhase = false;
        }
      }
    });

    // Sesión ya restaurada al montar.
    final auth = ref.watch(authProvider).valueOrNull;
    if (auth != null && auth.isAuthenticated && !_autoStartChecked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoStart());
    }

    // El editor avisa que el documento está listo vía phase waitingEditor +
    // targets montados; escuchamos seed/phase desde el provider.
    ref.listen(onboardingProvider, (previous, next) {
      if (next.phase == OnboardingPhase.waitingEditor &&
          previous?.phase != OnboardingPhase.waitingEditor) {
        // Espera a que el editor monte targets (delay corto + reintento).
        Future<void>.delayed(const Duration(milliseconds: 500), () {
          if (!mounted) return;
          _tryStartEditorIntro();
        });
      }
    });

    // Canal para "Ver tutorial" desde Configuración.
    ref.listen(onboardingRestartRequestProvider, (previous, next) {
      if (next > (previous ?? 0)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _restartFromSettings();
        });
      }
    });

    // El editor puede pedir reintento cuando el documento ya está visible.
    ref.listen(onboardingEditorReadyTickProvider, (previous, next) {
      if (next > (previous ?? 0)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _tryStartEditorIntro();
        });
      }
    });

    // El diálogo de plantillas ya montó el target "En blanco".
    ref.listen(onboardingTemplatePickerReadyTickProvider, (previous, next) {
      if (next > (previous ?? 0)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _tryStartTemplateBlankShowcase();
        });
      }
    });

    // Tras Guardar en perfil, seguimos a Proformas.
    ref.listen(onboardingProfileSavedTickProvider, (previous, next) {
      if (next > (previous ?? 0)) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          final phase = ref.read(onboardingProvider).phase;
          if (phase != OnboardingPhase.awaitingProfileSave &&
              phase != OnboardingPhase.profile) {
            return;
          }
          await _goToListPhase();
        });
      }
    });

    return const SizedBox.shrink();
  }
}

/// Incrementar para pedir relanzar el tour desde UI.
final onboardingRestartRequestProvider =
    NotifierProvider<OnboardingTickNotifier, int>(OnboardingTickNotifier.new);

/// Incrementar cuando el editor tiene el documento listo para showcase.
final onboardingEditorReadyTickProvider =
    NotifierProvider<OnboardingTickNotifier, int>(OnboardingTickNotifier.new);

/// Pedir a Proformas que abra el selector (paso del tour).
final onboardingOpenTemplatePickerTickProvider =
    NotifierProvider<OnboardingTickNotifier, int>(OnboardingTickNotifier.new);

/// El diálogo de plantillas ya pintó los targets del tour.
final onboardingTemplatePickerReadyTickProvider =
    NotifierProvider<OnboardingTickNotifier, int>(OnboardingTickNotifier.new);

/// Confirmar "En blanco" desde el paso del tour.
final onboardingSelectTourBlankTickProvider =
    NotifierProvider<OnboardingTickNotifier, int>(OnboardingTickNotifier.new);

/// El usuario guardó el perfil durante el tour.
final onboardingProfileSavedTickProvider =
    NotifierProvider<OnboardingTickNotifier, int>(OnboardingTickNotifier.new);

class OnboardingTickNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}
