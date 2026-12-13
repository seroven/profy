import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:showcaseview/showcaseview.dart';

import 'providers/onboarding_provider.dart';

/// Avance del tutorial al completar la acción del paso actual.
abstract final class TourActions {
  static ShowcaseView? _viewOrNull() {
    try {
      return ShowcaseView.get();
    } catch (_) {
      return null;
    }
  }

  /// Si el paso activo es [expectedKey], pasa al siguiente (o termina la fase).
  static bool advanceIfShowing(GlobalKey expectedKey) {
    final view = _viewOrNull();
    if (view == null || !view.isShowcaseRunning) return false;
    if (view.getActiveShowcaseKey != expectedKey) return false;
    view.next(force: true);
    return true;
  }

  /// Cierra el overlay sin marcar el tour como omitido/terminado.
  static void dismissQuietly(WidgetRef ref) {
    final view = _viewOrNull();
    if (view == null || !view.isShowcaseRunning) return;
    ref.read(onboardingProvider.notifier).armIgnoreDismiss();
    view.dismiss();
  }

  static bool get isRunning {
    final view = _viewOrNull();
    return view?.isShowcaseRunning ?? false;
  }

  static GlobalKey? get activeKey => _viewOrNull()?.getActiveShowcaseKey;
}
