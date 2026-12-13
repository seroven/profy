import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/widgets/acrylic_surface.dart';
import '../../../shared/widgets/app_loading_panel.dart';
import '../../onboarding/onboarding_keys.dart';
import '../../onboarding/providers/onboarding_provider.dart';
import '../../onboarding/widgets/onboarding_bootstrap.dart';
import '../../onboarding/widgets/tour_showcase.dart';
import '../providers/template_providers.dart';

sealed class TemplatePickResult {
  const TemplatePickResult();
}

class TemplatePickBlank extends TemplatePickResult {
  const TemplatePickBlank();
}

class TemplatePickSelected extends TemplatePickResult {
  const TemplatePickSelected(this.template);
  final Template template;
}

/// `null` = cancelado; [TemplatePickBlank] / [TemplatePickSelected] = confirmado.
Future<TemplatePickResult?> showTemplatePickerSheet(
  BuildContext context, {
  bool forTour = false,
}) {
  return showDialog<TemplatePickResult>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: !forTour,
    builder: (context) => _TemplatePickerDialog(forTour: forTour),
  );
}

class _TemplatePickerDialog extends ConsumerStatefulWidget {
  const _TemplatePickerDialog({this.forTour = false});

  final bool forTour;

  @override
  ConsumerState<_TemplatePickerDialog> createState() =>
      _TemplatePickerDialogState();
}

class _TemplatePickerDialogState extends ConsumerState<_TemplatePickerDialog> {
  @override
  void initState() {
    super.initState();
    if (widget.forTour) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(onboardingTemplatePickerReadyTickProvider.notifier).bump();
      });
    }
  }

  void _dismissTourOverlayIfNeeded() {
    if (!widget.forTour) return;
    try {
      final showcase = ShowcaseView.get();
      if (showcase.isShowcaseRunning) {
        ref.read(onboardingProvider.notifier).armIgnoreDismiss();
        showcase.dismiss();
      }
    } catch (_) {
      // Showcase no registrado: seguir con la selección.
    }
  }

  void _popBlank() {
    if (!mounted) return;
    _dismissTourOverlayIfNeeded();
    Navigator.of(context).pop(const TemplatePickBlank());
  }

  @override
  Widget build(BuildContext context) {
    final templatesAsync = ref.watch(templatesListProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.62;

    if (widget.forTour) {
      ref.listen(onboardingSelectTourBlankTickProvider, (previous, next) {
        if (next > (previous ?? 0)) {
          _popBlank();
        }
      });
    }

    final blankTile = ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.note_add_outlined,
        color: colorScheme.primary,
      ),
      title: const Text('En blanco'),
      subtitle: const Text('Documento vacío'),
      onTap: _popBlank,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: AcrylicSurface(
        borderRadius: BorderRadius.circular(22),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Nueva proforma',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Elige una plantilla o empieza en blanco',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.72),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.forTour)
                  TourShowcase(
                    showcaseKey: OnboardingKeys.templateBlank,
                    title: '¿Cómo quieres empezar?',
                    description:
                        'Puedes usar una plantilla ya armada, o empezar vacío. '
                        'La primera vez es más fácil tocar Siguiente y empezar en blanco.',
                    child: blankTile,
                  )
                else
                  blankTile,
                Divider(
                  height: 20,
                  color: colorScheme.outline.withValues(alpha: 0.25),
                ),
                Flexible(
                  child: templatesAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: AppLoadingPanel(message: 'Cargando plantillas…'),
                    ),
                    error: (error, stackTrace) => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('No se pudieron cargar las plantillas'),
                    ),
                    data: (templates) {
                      if (templates.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'No hay plantillas registradas.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface
                                  .withValues(alpha: 0.65),
                            ),
                          ),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: templates.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 2),
                        itemBuilder: (context, index) {
                          final template = templates[index];
                          final name = template.name.trim().isEmpty
                              ? 'Sin nombre'
                              : template.name.trim();
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.dashboard_customize_outlined,
                              color: colorScheme.primary,
                            ),
                            title: Text(name),
                            onTap: () {
                              _dismissTourOverlayIfNeeded();
                              Navigator.of(context).pop(
                                TemplatePickSelected(template),
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: widget.forTour
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Cancelar'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
