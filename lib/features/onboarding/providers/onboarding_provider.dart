import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';
import '../../settings/providers/settings_providers.dart';
import '../models/onboarding_phase.dart';
import '../services/onboarding_service.dart';

final onboardingServiceProvider = FutureProvider<OnboardingService>((ref) async {
  final prefs = await ref.watch(sharedPreferencesProvider.future);
  return OnboardingService(prefs);
});

class OnboardingState {
  const OnboardingState({
    this.phase = OnboardingPhase.idle,
    this.completed = false,
    this.loaded = false,
    this.seedTable = false,
  });

  final OnboardingPhase phase;
  final bool completed;
  final bool loaded;

  /// El editor debe insertar una tabla de ejemplo si aún no hay bloques.
  final bool seedTable;

  bool get isActive =>
      phase != OnboardingPhase.idle && phase != OnboardingPhase.creating;

  bool get skipDocumentDelay =>
      phase == OnboardingPhase.waitingEditor ||
      phase == OnboardingPhase.editorIntro ||
      phase == OnboardingPhase.editorTable ||
      phase == OnboardingPhase.creating ||
      phase == OnboardingPhase.templatePicker;

  bool get isGuidingCreate =>
      phase == OnboardingPhase.list ||
      phase == OnboardingPhase.templatePicker ||
      phase == OnboardingPhase.creating;

  bool get isAwaitingProfileSave =>
      phase == OnboardingPhase.awaitingProfileSave ||
      phase == OnboardingPhase.profile;

  OnboardingState copyWith({
    OnboardingPhase? phase,
    bool? completed,
    bool? loaded,
    bool? seedTable,
  }) {
    return OnboardingState(
      phase: phase ?? this.phase,
      completed: completed ?? this.completed,
      loaded: loaded ?? this.loaded,
      seedTable: seedTable ?? this.seedTable,
    );
  }
}

final onboardingProvider =
    NotifierProvider<OnboardingNotifier, OnboardingState>(OnboardingNotifier.new);

class OnboardingNotifier extends Notifier<OnboardingState> {
  bool _ignoreNextDismiss = false;

  void armIgnoreDismiss() => _ignoreNextDismiss = true;

  bool consumeIgnoreDismiss() {
    final value = _ignoreNextDismiss;
    _ignoreNextDismiss = false;
    return value;
  }

  @override
  OnboardingState build() {
    ref.listen(currentUserIdProvider, (previous, next) {
      if (next != null && next != previous) {
        _loadForUser(next);
      } else if (next == null) {
        state = const OnboardingState();
      }
    });

    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      Future.microtask(() => _loadForUser(userId));
    }
    return const OnboardingState();
  }

  Future<void> _loadForUser(int userId) async {
    final service = await ref.read(onboardingServiceProvider.future);
    final done = await service.isDone(userId);
    final currentUser = ref.read(currentUserIdProvider);
    if (currentUser != userId) return;
    state = OnboardingState(completed: done, loaded: true);
  }

  Future<bool> shouldAutoStart() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return false;
    if (!state.loaded) {
      await _loadForUser(userId);
    }
    return state.loaded && !state.completed && state.phase == OnboardingPhase.idle;
  }

  void beginProfile() {
    state = state.copyWith(
      phase: OnboardingPhase.profile,
      seedTable: false,
    );
  }

  /// Tips del perfil listos: el usuario rellena y guarda para continuar.
  void beginAwaitingProfileSave() {
    state = state.copyWith(phase: OnboardingPhase.awaitingProfileSave);
  }

  void beginList() {
    state = state.copyWith(phase: OnboardingPhase.list);
  }

  void beginTemplatePicker() {
    state = state.copyWith(phase: OnboardingPhase.templatePicker);
  }

  void beginCreating() {
    state = state.copyWith(phase: OnboardingPhase.creating);
  }

  void beginWaitingEditor() {
    state = state.copyWith(phase: OnboardingPhase.waitingEditor);
  }

  void beginEditorIntro() {
    state = state.copyWith(phase: OnboardingPhase.editorIntro);
  }

  void requestSeedTableAndBeginTablePhase() {
    state = state.copyWith(
      phase: OnboardingPhase.editorTable,
      seedTable: true,
    );
  }

  void clearSeedTable() {
    if (!state.seedTable) return;
    state = state.copyWith(seedTable: false);
  }

  Future<void> completeTour() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      final service = await ref.read(onboardingServiceProvider.future);
      await service.markDone(userId);
    }
    state = state.copyWith(
      phase: OnboardingPhase.idle,
      completed: true,
      seedTable: false,
    );
  }

  /// Relanza desde Configuración: limpia el flag y arranca en perfil.
  Future<void> restartTour() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final service = await ref.read(onboardingServiceProvider.future);
    await service.reset(userId);
    state = state.copyWith(
      completed: false,
      loaded: true,
      phase: OnboardingPhase.idle,
      seedTable: false,
    );
  }
}
