import 'package:flutter/material.dart';

import '../../proformas/screens/proforma_screen.dart';
import '../../settings/screens/edit_profile_screen.dart';
import '../onboarding_keys.dart';

/// Cosas que el usuario hace en la app y que pueden completar un paso.
enum TutorialEvent {
  profileSaved,
  newProformaTapped,
  templatePicked,
  blockMenuOpened,
  tableAdded,
  itemSheetOpened,
  itemSheetClosed,
  renameOpened,
  renameClosed,
  menuOpened,
}

/// Cómo se presenta un paso.
enum TutorialLayout {
  /// Tarjeta al centro sobre fondo atenuado (bienvenida / cierre).
  centered,

  /// Tarjeta fija abajo, sin bloquear la pantalla (el usuario escribe libre).
  dock,

  /// Resalta un control y bloquea todo lo demás: solo se puede tocar eso.
  spotlight,
}

/// Pasos del tutorial, en orden. Cada paso declara su propio contenido, su
/// objetivo y qué lo completa: así el flujo se lee de arriba abajo sin buscar
/// en varios archivos.
enum TutorialStep {
  welcome(
    layout: TutorialLayout.centered,
    icon: Icons.waving_hand_rounded,
    title: '¡Bienvenido a Profy!',
    body:
        'Te enseño a crear tu primera proforma, paso a paso. '
        'Toma unos 2 minutos.\n\n'
        'Si quieres repetirlo otro día, lo encuentras en '
        'Configuración → Ayuda.',
    primaryLabel: 'Empezar',
    skipLabel: 'Ahora no',
    route: null,
  ),
  profile(
    layout: TutorialLayout.dock,
    icon: Icons.badge_outlined,
    title: 'Tus datos',
    body:
        'Escribe tu nombre, teléfono y lo que tengas a mano. '
        'Saldrá en tus proformas.',
    primaryLabel: 'Ya terminé',
    skipLabel: 'Saltar este paso',
    route: EditProfileScreen.routePath,
  ),
  profileSave(
    layout: TutorialLayout.spotlight,
    icon: Icons.save_outlined,
    title: 'Guarda tus datos',
    body: 'Toca el botón Guardar.',
    advanceOn: TutorialEvent.profileSaved,
    route: EditProfileScreen.routePath,
  ),
  newProforma(
    layout: TutorialLayout.spotlight,
    icon: Icons.add_circle_outline_rounded,
    title: 'Crea una proforma',
    body: 'Toca el botón Nueva proforma.',
    advanceOn: TutorialEvent.newProformaTapped,
    route: ProformaScreen.routePath,
  ),
  templateBlank(
    layout: TutorialLayout.spotlight,
    icon: Icons.note_add_outlined,
    title: 'Empieza en blanco',
    body:
        'Toca «En blanco». Así armas tu documento desde cero, '
        'a tu manera.',
    advanceOn: TutorialEvent.templatePicked,
    fallback: 'newProforma',
  ),
  client(
    layout: TutorialLayout.spotlight,
    icon: Icons.person_outline_rounded,
    title: '¿Para quién es?',
    body:
        'Toca el campo y escribe el nombre de tu cliente. '
        'Lo demás es opcional.',
    primaryLabel: 'Listo',
    needsReady: true,
    readyHint: 'Escribe un nombre para continuar',
  ),
  addBlock(
    layout: TutorialLayout.spotlight,
    icon: Icons.dashboard_customize_outlined,
    title: 'Arma tu documento',
    body:
        'Un documento se arma con bloques. '
        'Toca el botón Agregar bloque.',
    advanceOn: TutorialEvent.blockMenuOpened,
  ),
  chooseTable(
    layout: TutorialLayout.spotlight,
    icon: Icons.table_chart_outlined,
    title: 'Elige «Tabla»',
    body:
        'La tabla es donde pones lo que vas a cobrar: '
        'trabajos, materiales y precios.',
    advanceOn: TutorialEvent.tableAdded,
    fallback: 'addBlock',
  ),
  renameTable(
    layout: TutorialLayout.spotlight,
    icon: Icons.edit_outlined,
    title: 'Ponle nombre a la tabla',
    body:
        'Toca el nombre subrayado para cambiarlo. Las secciones '
        'funcionan igual.',
    advanceOn: TutorialEvent.renameOpened,
  ),
  renameFill(
    layout: TutorialLayout.spotlight,
    icon: Icons.drive_file_rename_outline_rounded,
    title: 'Escribe el nombre',
    body: 'Escribe un nombre y toca Guardar.',
    advanceOn: TutorialEvent.renameClosed,
  ),
  addItem(
    layout: TutorialLayout.spotlight,
    icon: Icons.add_rounded,
    title: 'Agrega tu primer ítem',
    body:
        'Un ítem es un trabajo o material que cobras. '
        'Dentro de la tabla, toca el botón Agregar ítem.',
    advanceOn: TutorialEvent.itemSheetOpened,
  ),
  fillItem(
    layout: TutorialLayout.spotlight,
    icon: Icons.edit_note_rounded,
    title: 'Llena el ítem',
    body:
        'Escribe qué trabajo es, la cantidad y el precio. '
        'Abajo verás el total. Al terminar toca Listo.',
    advanceOn: TutorialEvent.itemSheetClosed,
  ),
  sectionMenu(
    layout: TutorialLayout.spotlight,
    icon: Icons.more_horiz_rounded,
    title: 'Más opciones',
    body:
        'Cada tabla y sección tiene un botón con tres puntos. '
        'Tócalo en la sección.',
    advanceOn: TutorialEvent.menuOpened,
  ),
  menuInfo(
    layout: TutorialLayout.spotlight,
    icon: Icons.tune_rounded,
    title: 'Todo está aquí',
    body:
        'Desde aquí cambias el nombre, agregas sumas o descuentos y '
        'eliminas. Para renombrar también puedes tocar el nombre.',
    primaryLabel: 'Entendido',
    fallback: 'sectionMenu',
  ),
  moreBlocks(
    layout: TutorialLayout.spotlight,
    icon: Icons.dashboard_customize_outlined,
    title: 'Hay más bloques',
    body: 'Tu documento puede llevar más cosas. Toca Agregar otro bloque.',
    advanceOn: TutorialEvent.blockMenuOpened,
  ),
  blockTypes(
    layout: TutorialLayout.spotlight,
    icon: Icons.view_list_outlined,
    title: 'Tipos de bloque',
    body:
        'Texto: notas, garantía o condiciones.\n'
        'Perfil: tus datos de contacto.\n'
        'Medios de pago: cómo te pagan.\n'
        'Agrégalos cuando los necesites.',
    primaryLabel: 'Entendido',
    fallback: 'moreBlocks',
  ),
  finish(
    layout: TutorialLayout.spotlight,
    icon: Icons.check_circle_outline_rounded,
    title: 'Para terminar',
    body:
        'Cuando tu proforma esté lista, toca Guardar y terminar. '
        'Después podrás ver el PDF.',
    primaryLabel: 'Entendido',
  ),
  done(
    layout: TutorialLayout.centered,
    icon: Icons.celebration_rounded,
    title: '¡Ya sabes lo básico!',
    body:
        'Sigue llenando tu proforma con calma. '
        'Si te pierdes, puedes volver a ver esta guía en '
        'Configuración → Ayuda.',
    primaryLabel: 'Terminar',
  );

  const TutorialStep({
    required this.layout,
    required this.icon,
    required this.title,
    required this.body,
    this.primaryLabel,
    this.skipLabel,
    this.advanceOn,
    this.needsReady = false,
    this.readyHint,
    this.route,
    this.fallback,
  });

  final TutorialLayout layout;
  final IconData icon;
  final String title;
  final String body;

  /// Botón principal. Si es null, el paso se completa haciendo la acción real.
  final String? primaryLabel;

  /// Botón secundario opcional (p. ej. "Ahora no", "Saltar este paso").
  final String? skipLabel;

  /// Evento que completa el paso.
  final TutorialEvent? advanceOn;

  /// El botón principal queda deshabilitado hasta que la pantalla diga "listo".
  final bool needsReady;
  final String? readyHint;

  /// Pantalla donde ocurre el paso; el controlador navega ahí al entrar.
  final String? route;

  /// Nombre del paso al que volver si el objetivo desaparece (p. ej. el
  /// usuario cerró el menú con el gesto "atrás").
  final String? fallback;

  /// Control que se resalta. Null si el paso no señala nada.
  GlobalKey? get target => switch (this) {
    profileSave => OnboardingKeys.profileSave,
    newProforma => OnboardingKeys.newProforma,
    templateBlank => OnboardingKeys.templateBlank,
    client => OnboardingKeys.clientField,
    addBlock => OnboardingKeys.addBlock,
    chooseTable => OnboardingKeys.blockTable,
    renameTable => OnboardingKeys.tableRename,
    renameFill => OnboardingKeys.renameDialog,
    addItem => OnboardingKeys.firstTable,
    moreBlocks => OnboardingKeys.addBlock,
    blockTypes => OnboardingKeys.blockSheet,
    sectionMenu => OnboardingKeys.sectionMenu,
    menuInfo => OnboardingKeys.menuSheet,
    fillItem => OnboardingKeys.itemSheet,
    finish => OnboardingKeys.editorDone,
    _ => null,
  };

  TutorialStep? get fallbackStep =>
      fallback == null ? null : TutorialStep.values.byName(fallback!);

  /// Los pasos de bienvenida y cierre no cuentan en "Paso X de N".
  bool get isCounted => this != welcome && this != done;

  static int get countedTotal =>
      TutorialStep.values.where((s) => s.isCounted).length;

  int get number =>
      TutorialStep.values.where((s) => s.isCounted && s.index <= index).length;
}
