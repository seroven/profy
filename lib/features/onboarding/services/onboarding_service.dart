import 'package:shared_preferences/shared_preferences.dart';

class OnboardingService {
  OnboardingService(this._prefs);

  final SharedPreferences _prefs;

  static String _key(int userId) => 'onboarding_tour_done_$userId';

  Future<bool> isDone(int userId) async {
    return _prefs.getBool(_key(userId)) ?? false;
  }

  Future<void> markDone(int userId) async {
    await _prefs.setBool(_key(userId), true);
  }

  Future<void> reset(int userId) async {
    await _prefs.setBool(_key(userId), false);
  }
}
