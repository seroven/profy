import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/database/database_provider.dart';
import '../../settings/providers/settings_service_providers.dart';
import '../../settings/providers/theme_sync.dart';
import '../models/auth_state.dart';
import '../services/auth_service.dart';
import '../services/biometric_service.dart';
import '../services/password_hasher.dart';
import '../services/session_service.dart';

final sharedPreferencesProvider = FutureProvider<SharedPreferences>((ref) {
  return SharedPreferences.getInstance();
});

final sessionServiceProvider = FutureProvider<SessionService>((ref) async {
  final prefs = await ref.watch(sharedPreferencesProvider.future);
  return SessionService(prefs);
});

final biometricServiceProvider = FutureProvider<BiometricService>((ref) async {
  final prefs = await ref.watch(sharedPreferencesProvider.future);
  return BiometricService(prefs);
});

/// Si el dispositivo permite biometría/PIN y hay cuenta inscrita para desbloqueo.
final biometricUnlockAvailableProvider = FutureProvider<bool>((ref) async {
  final biometric = await ref.watch(biometricServiceProvider.future);
  if (!biometric.isEnabled || biometric.enrolledUserId == null) {
    return false;
  }
  return biometric.canAuthenticate();
});

final authServiceProvider = FutureProvider<AuthService>((ref) async {
  final database = ref.watch(databaseProvider);
  final sessionService = await ref.watch(sessionServiceProvider.future);
  return AuthService(
    database: database,
    passwordHasher: PasswordHasher(),
    sessionService: sessionService,
  );
});

final authProvider =
    AsyncNotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

class AuthNotifier extends AsyncNotifier<AuthState> {
  @override
  Future<AuthState> build() async {
    final service = await ref.watch(authServiceProvider.future);
    final bootstrap = await service.bootstrap();

    if (bootstrap.user != null) {
      await _ensureProfileAndTheme(bootstrap.user!.id);
      return AuthState(
        isAuthenticated: true,
        needsSetup: false,
        user: bootstrap.user,
      );
    }

    return AuthState.unauthenticated(needsSetup: bootstrap.needsSetup);
  }

  Future<void> _ensureProfileAndTheme(int userId) async {
    final ensured =
        await ref.read(profileBootstrapServiceProvider).ensureForUser(userId);
    applyPreferencesToThemeReader(
      ensured.preferences,
      read: ref.read,
    );
  }

  /// Retorna mensaje de error o `null` si el acceso fue exitoso.
  Future<String?> loginOrRegister({
    required String username,
    required String password,
  }) async {
    final service = await ref.read(authServiceProvider.future);

    try {
      final user = await service.loginOrRegister(
        username: username,
        password: password,
      );
      await _enableBiometricIfPossible(user.id);
      await _ensureProfileAndTheme(user.id);
      state = AsyncData(
        AuthState(
          isAuthenticated: true,
          needsSetup: false,
          user: user,
        ),
      );
      ref.invalidate(biometricUnlockAvailableProvider);
      return null;
    } on AuthException catch (error) {
      return error.message;
    } catch (_) {
      return 'No se pudo completar el acceso. Intenta de nuevo.';
    }
  }

  /// Desbloqueo con huella / Face ID / PIN del dispositivo.
  /// Retorna error o `null` si ok. `cancelled` si el usuario canceló el prompt.
  Future<String?> loginWithBiometrics() async {
    final biometric = await ref.read(biometricServiceProvider.future);
    final userId = biometric.enrolledUserId;
    if (!biometric.isEnabled || userId == null) {
      return 'El ingreso biométrico no está configurado';
    }

    final can = await biometric.canAuthenticate();
    if (!can) {
      return 'Este dispositivo no tiene biometría o bloqueo disponibles';
    }

    final ok = await biometric.authenticate(
      reason: 'Desbloquea Profy para continuar',
    );
    if (!ok) {
      return 'cancelled';
    }

    final service = await ref.read(authServiceProvider.future);
    try {
      final user = await service.loginWithUserId(userId);
      await _ensureProfileAndTheme(user.id);
      state = AsyncData(
        AuthState(
          isAuthenticated: true,
          needsSetup: false,
          user: user,
        ),
      );
      return null;
    } on AuthException catch (error) {
      await biometric.disable();
      ref.invalidate(biometricUnlockAvailableProvider);
      return error.message;
    } catch (_) {
      return 'No se pudo desbloquear con biometría';
    }
  }

  Future<void> _enableBiometricIfPossible(int userId) async {
    try {
      final biometric = await ref.read(biometricServiceProvider.future);
      if (await biometric.canAuthenticate()) {
        await biometric.enableForUser(userId);
      }
    } catch (_) {
      // Sin biometría no bloquea el login normal.
    }
  }

  Future<bool> setBiometricUnlockEnabled(bool enabled) async {
    final biometric = await ref.read(biometricServiceProvider.future);
    if (!enabled) {
      await biometric.disable();
      ref.invalidate(biometricUnlockAvailableProvider);
      return true;
    }

    final userId = state.valueOrNull?.user?.id;
    if (userId == null) return false;
    if (!await biometric.canAuthenticate()) return false;

    final ok = await biometric.authenticate(
      reason: 'Confirma para activar el ingreso biométrico',
    );
    if (!ok) return false;

    await biometric.enableForUser(userId);
    ref.invalidate(biometricUnlockAvailableProvider);
    return true;
  }

  Future<void> logout() async {
    final service = await ref.read(authServiceProvider.future);
    await service.logout();
    final needsSetup = !(await service.hasUsers());
    state = AsyncData(AuthState.unauthenticated(needsSetup: needsSetup));
  }

  Future<void> reloadUser() async {
    final current = state.valueOrNull;
    final userId = current?.user?.id;
    if (current == null || userId == null) return;

    final database = ref.read(databaseProvider);
    final user = await (database.select(database.users)
          ..where((t) => t.id.equals(userId)))
        .getSingle();

    state = AsyncData(
      current.copyWith(
        isAuthenticated: true,
        needsSetup: false,
        user: user,
      ),
    );
  }

  Future<void> touchSession() async {
    final current = state.valueOrNull;
    if (current == null || !current.isAuthenticated) return;

    final service = await ref.read(authServiceProvider.future);
    await service.touchSession();
  }

  Future<void> ensureSessionValid() async {
    final current = state.valueOrNull;
    if (current == null || !current.isAuthenticated) return;

    final service = await ref.read(authServiceProvider.future);
    final user = await service.restoreSession();
    if (user == null) {
      final needsSetup = !(await service.hasUsers());
      state = AsyncData(AuthState.unauthenticated(needsSetup: needsSetup));
    }
  }
}
