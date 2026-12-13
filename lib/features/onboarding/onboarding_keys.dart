import 'package:flutter/material.dart';

/// GlobalKeys de los widgets que el tutorial resalta.
///
/// Cada key se asigna directamente al widget que se quiere señalar (el campo,
/// el botón, la opción del menú), no a un contenedor, para que el recuadro
/// resaltado coincida con el control real.
abstract final class OnboardingKeys {
  static final profileSave = GlobalKey(debugLabel: 'tutorial.profileSave');
  static final newProforma = GlobalKey(debugLabel: 'tutorial.newProforma');
  static final templateBlank = GlobalKey(debugLabel: 'tutorial.templateBlank');
  static final clientField = GlobalKey(debugLabel: 'tutorial.clientField');
  static final addBlock = GlobalKey(debugLabel: 'tutorial.addBlock');
  static final blockTable = GlobalKey(debugLabel: 'tutorial.blockTable');
  static final firstTable = GlobalKey(debugLabel: 'tutorial.firstTable');
  static final tableRename = GlobalKey(debugLabel: 'tutorial.tableRename');
  static final menuSheet = GlobalKey(debugLabel: 'tutorial.menuSheet');
  static final sectionMenu = GlobalKey(debugLabel: 'tutorial.sectionMenu');
  static final renameDialog = GlobalKey(debugLabel: 'tutorial.renameDialog');
  static final blockSheet = GlobalKey(debugLabel: 'tutorial.blockSheet');
  static final itemSheet = GlobalKey(debugLabel: 'tutorial.itemSheet');
  static final editorDone = GlobalKey(debugLabel: 'tutorial.editorDone');
}
