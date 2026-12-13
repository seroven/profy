import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferencias + prompt biométrico para desbloquear la cuenta local.
class BiometricService {
  BiometricService(this._prefs, {LocalAuthentication? auth})
      : _auth = auth ?? LocalAuthentication();

  final SharedPreferences _prefs;
  final LocalAuthentication _auth;

  static const _enabledKey = 'biometric_unlock_enabled';
  static const _userIdKey = 'biometric_unlock_user_id';

  bool get isEnabled => _prefs.getBool(_enabledKey) ?? false;

  int? get enrolledUserId => _prefs.getInt(_userIdKey);

  Future<void> enableForUser(int userId) async {
    await _prefs.setBool(_enabledKey, true);
    await _prefs.setInt(_userIdKey, userId);
  }

  Future<void> disable() async {
    await _prefs.setBool(_enabledKey, false);
    await _prefs.remove(_userIdKey);
  }

  /// Dispositivo con biometría (o PIN de dispositivo como respaldo).
  Future<bool> canAuthenticate() async {
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) return false;
      final canCheck = await _auth.canCheckBiometrics;
      final biometrics = await _auth.getAvailableBiometrics();
      return canCheck || biometrics.isNotEmpty || supported;
    } on PlatformException {
      return false;
    }
  }

  /// `true` si el usuario se autenticó; `false` si canceló o falló.
  Future<bool> authenticate({
    String reason = 'Usa tu huella o el desbloqueo del dispositivo',
  }) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on PlatformException {
      return false;
    }
  }
}
