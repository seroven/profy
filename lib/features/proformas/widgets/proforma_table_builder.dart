import 'dart:io';
import 'dart:math' as math;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/theme/app_motion.dart';
import '../../../shared/widgets/acrylic_surface.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_confirm_dialog.dart';
import '../../onboarding/models/tutorial_step.dart';
import '../../onboarding/onboarding_keys.dart';
import '../../onboarding/providers/tutorial_controller.dart';
import '../../settings/models/measure_unit.dart';
import '../../settings/models/payment_method_type.dart';
import '../../../core/database/app_database.dart';
import '../../settings/providers/settings_providers.dart';
import '../models/proforma_document.dart';
import '../models/proforma_totals.dart';

typedef ProformaDocumentChanged = void Function(ProformaDocument document);

/// Paso horizontal único entre niveles (sección → subsección → fila).
const double _indentStep = 16;

/// Altura de cabecera con chip/monto (equivale a IconButton; evita colapso en solo lectura).
const double _metaHeaderHeight = 40;

/// Espacio entre cabecera (chip) e input con label flotante.
const double _headerToFieldGap = 6;

/// Campo (`ValueKey`) que debe recibir foco tras crear un bloque/fila.
class _PendingFieldFocus {
  static String? _fieldId;

  static void request(String fieldId) => _fieldId = fieldId;

  static bool take(String fieldId) {
    if (_fieldId != fieldId) return false;
    _fieldId = null;
    return true;
  }
}

/// Ítem recién creado cuya hoja de edición debe abrirse sola.
class _PendingItemSheet {
  static String? _itemId;

  static void request(String itemId) => _itemId = itemId;

  static bool take(String itemId) {
    if (_itemId != itemId) return false;
    _itemId = null;
    return true;
  }
}

/// Propaga si el documento es solo lectura (proforma terminada).
class _DocEditScope extends InheritedWidget {
  const _DocEditScope({required this.readOnly, required super.child});

  final bool readOnly;

  static bool readOnlyOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_DocEditScope>()
            ?.readOnly ??
        false;
  }

  @override
  bool updateShouldNotify(_DocEditScope oldWidget) =>
      readOnly != oldWidget.readOnly;
}

Future<void> _confirmDelete(
  BuildContext context, {
  required String title,
  required String description,
  required VoidCallback onConfirm,
}) {
  return AppConfirmDialog.show(
    context,
    title: title,
    description: description,
    confirmLabel: 'Eliminar',
    cancelLabel: 'Cancelar',
    destructive: true,
    onConfirm: onConfirm,
  );
}

/// Builder de documento: tablas, texto, perfil y medios de pago.
class ProformaTableBuilder extends StatelessWidget {
  const ProformaTableBuilder({
    super.key,
    required this.document,
    required this.defaultUnit,
    required this.onChanged,
    this.readOnly = false,
    this.textImageFolder = 'proforma_text',
    this.addBlockKey,
    this.firstTableKey,
  });

  final ProformaDocument document;
  final MeasureUnit defaultUnit;
  final ProformaDocumentChanged onChanged;
  final bool readOnly;

  /// Carpeta bajo `profy_images/` para adjuntos de bloques de texto.
  final String textImageFolder;

  /// Targets opcionales del tutorial guiado.
  final GlobalKey? addBlockKey;
  final GlobalKey? firstTableKey;

  List<ProformaBlock> get _blocks => List<ProformaBlock>.from(document.blocks);

  /// Solo la primera tabla recibe la key del tutorial (una GlobalKey no puede
  /// estar en dos widgets a la vez).
  String? get _firstTableId =>
      document.blocks.whereType<ProformaTableBlock>().firstOrNull?.id;

  void _emit(List<ProformaBlock> blocks) {
    onChanged(document.copyWith(blocks: blocks));
  }

  void _replaceBlock(ProformaBlock block) {
    _emit([
      for (final item in _blocks)
        if (item.id == block.id) block else item,
    ]);
  }

  void _removeBlock(String blockId) {
    _emit(_blocks.where((block) => block.id != blockId).toList());
  }

  void _addBlock(ProformaBlock block) {
    _emit([..._blocks, block]);
  }

  void _reorderBlocks(int oldIndex, int newIndex) {
    final blocks = _blocks;
    final moved = blocks.removeAt(oldIndex);
    blocks.insert(newIndex, moved);
    _emit(blocks);
  }

  List<_AddAction> _documentActions() {
    final hasProfile = _blocks.any((b) => b is ProformaProfileBlock);
    final hasPayments = _blocks.any((b) => b is ProformaPaymentMethodsBlock);
    return [
      _AddAction(
        id: 'table',
        label: 'Tabla',
        icon: Icons.table_chart_outlined,
        tutorialKey: OnboardingKeys.blockTable,
      ),
      const _AddAction(id: 'text', label: 'Texto', icon: Icons.notes_rounded),
      if (!hasProfile)
        const _AddAction(
          id: 'profile',
          label: 'Perfil',
          icon: Icons.person_outline_rounded,
        ),
      if (!hasPayments)
        const _AddAction(
          id: 'payment',
          label: 'Medios de pago',
          icon: Icons.payments_outlined,
        ),
    ];
  }

  void _onDocumentAction(String id) {
    switch (id) {
      case 'table':
        _addBlock(ProformaTableBlock.create());
      case 'text':
        _addBlock(ProformaTextBlock.create());
      case 'profile':
        _addBlock(ProformaProfileBlock.create());
      case 'payment':
        _addBlock(ProformaPaymentMethodsBlock.create());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final actions = _documentActions();
    final blocks = _blocks;
    final helpText = readOnly
        ? 'Vista del documento. Reabre como borrador para editar.'
        : blocks.length > 1
        ? 'Usa ≡ junto a eliminar para reordenar bloques.'
        : 'Agrega tablas, textos, perfil o medios de pago al documento.';

    return _DocEditScope(
      readOnly: readOnly,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Documento', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            helpText,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 14),
          if (blocks.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                readOnly
                    ? 'El documento está vacío.'
                    : 'El documento está vacío. Agrega el primer bloque.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            )
          else if (readOnly)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < blocks.length; index++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: index == blocks.length - 1 ? 0 : 14,
                    ),
                    child: _blockEditor(
                      blocks[index],
                      reorderHandle: const SizedBox.shrink(),
                    ),
                  ),
              ],
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: blocks.length,
              onReorderItem: _reorderBlocks,
              onReorderStart: (_) => HapticFeedback.selectionClick(),
              proxyDecorator: (child, index, animation) {
                return AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) {
                    final t = Curves.easeOut.transform(animation.value);
                    return Material(
                      color: Colors.transparent,
                      elevation: 2 + 4 * t,
                      shadowColor: colorScheme.shadow.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(16),
                      child: child,
                    );
                  },
                );
              },
              itemBuilder: (context, index) {
                final block = blocks[index];
                final Widget reorderHandle = blocks.length < 2
                    ? const SizedBox.shrink()
                    : ReorderableDragStartListener(
                        index: index,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Icon(
                            Icons.drag_handle_rounded,
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),
                      );
                return Padding(
                  key: ValueKey(block.id),
                  padding: EdgeInsets.only(
                    bottom: index == blocks.length - 1 ? 0 : 14,
                  ),
                  child: _blockEditor(block, reorderHandle: reorderHandle),
                );
              },
            ),
          if (!readOnly) ...[
            const SizedBox(height: 14),
            AppButton(
              key: addBlockKey,
              label: blocks.isEmpty ? 'Agregar bloque' : 'Agregar otro bloque',
              icon: Icons.add_rounded,
              onPressed: () => _openDocumentMenu(context, actions),
            ),
          ],
        ],
      ),
    );
  }

  Widget _blockEditor(ProformaBlock block, {required Widget reorderHandle}) {
    return switch (block) {
      final ProformaTableBlock table => _TableBlock(
        table: table,
        defaultUnit: defaultUnit,
        reorderHandle: reorderHandle,
        onChanged: _replaceBlock,
        onRemove: () => _removeBlock(table.id),
        tableKey: block.id == _firstTableId ? firstTableKey : null,
        renameKey: block.id == _firstTableId
            ? OnboardingKeys.tableRename
            : null,
        menuKey: block.id == _firstTableId ? OnboardingKeys.sectionMenu : null,
      ),
      final ProformaTextBlock text => _TextBlockEditor(
        block: text,
        imageFolder: textImageFolder,
        reorderHandle: reorderHandle,
        onChanged: _replaceBlock,
        onRemove: () => _removeBlock(text.id),
      ),
      final ProformaProfileBlock profile => _ProfileBlockPreview(
        reorderHandle: reorderHandle,
        onRemove: () => _removeBlock(profile.id),
      ),
      final ProformaPaymentMethodsBlock payment => _PaymentMethodsBlockPreview(
        reorderHandle: reorderHandle,
        onRemove: () => _removeBlock(payment.id),
      ),
    };
  }

  Future<void> _openDocumentMenu(
    BuildContext context,
    List<_AddAction> actions,
  ) async {
    TutorialEvents.notify(context, TutorialEvent.blockMenuOpened);
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, ref, _) {
            // El paso informativo del tutorial cierra el menú al continuar.
            ref.listen<TutorialStep?>(tutorialProvider.select((s) => s.step), (
              previous,
              next,
            ) {
              if (previous == TutorialStep.blockTypes &&
                  next != TutorialStep.blockTypes &&
                  next != TutorialStep.moreBlocks) {
                Navigator.of(sheetContext).pop();
              }
            });
            return SafeArea(
              child: Column(
                key: OnboardingKeys.blockSheet,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final action in actions)
                    ListTile(
                      key: action.tutorialKey,
                      leading: Icon(action.icon),
                      title: Text(action.label),
                      onTap: () => Navigator.of(sheetContext).pop(action.id),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
    if (selected != null) {
      _onDocumentAction(selected);
      if (selected == 'table' && context.mounted) {
        TutorialEvents.notify(context, TutorialEvent.tableAdded);
      }
    }
  }
}

class _TextBlockEditor extends ConsumerStatefulWidget {
  const _TextBlockEditor({
    required this.block,
    required this.imageFolder,
    required this.onChanged,
    required this.onRemove,
    required this.reorderHandle,
  });

  final ProformaTextBlock block;
  final String imageFolder;
  final ValueChanged<ProformaBlock> onChanged;
  final VoidCallback onRemove;
  final Widget reorderHandle;

  @override
  ConsumerState<_TextBlockEditor> createState() => _TextBlockEditorState();
}

class _TextBlockEditorState extends ConsumerState<_TextBlockEditor> {
  late final TextEditingController _contentController;
  late final FocusNode _contentFocus;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _contentController = TextEditingController(text: widget.block.content);
    _contentFocus = FocusNode();
  }

  @override
  void didUpdateWidget(covariant _TextBlockEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.id != widget.block.id) {
      _contentController.text = widget.block.content;
    } else if (widget.block.content != _contentController.text &&
        !_contentFocus.hasFocus) {
      _contentController.text = widget.block.content;
    }
  }

  @override
  void dispose() {
    _contentController.dispose();
    _contentFocus.dispose();
    super.dispose();
  }

  void _emitContent() {
    widget.onChanged(widget.block.copyWith(content: _contentController.text));
  }

  Future<void> _pickEmoji() async {
    final colorScheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: colorScheme.surface,
      constraints: BoxConstraints(
        minWidth: screenWidth,
        maxWidth: screenWidth,
        maxHeight: 420,
      ),
      builder: (sheetContext) {
        return Material(
          color: colorScheme.surface,
          child: SizedBox(
            width: screenWidth,
            height: 360,
            child: EmojiPicker(
              onEmojiSelected: (category, emoji) {
                Navigator.of(sheetContext).pop(emoji.emoji);
              },
              config: Config(
                height: 360,
                // En algunos Android el filtro nativo deja el picker en blanco.
                checkPlatformCompatibility: false,
                viewOrderConfig: const ViewOrderConfig(
                  top: EmojiPickerItem.categoryBar,
                  middle: EmojiPickerItem.emojiView,
                  bottom: EmojiPickerItem.searchBar,
                ),
                emojiViewConfig: EmojiViewConfig(
                  backgroundColor: colorScheme.surface,
                  columns: 8,
                  loadingIndicator: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  noRecents: Text(
                    'Sin recientes',
                    style: TextStyle(
                      fontSize: 16,
                      color: colorScheme.onSurface.withValues(alpha: 0.45),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                categoryViewConfig: CategoryViewConfig(
                  initCategory: Category.SMILEYS,
                  recentTabBehavior: RecentTabBehavior.NONE,
                  backgroundColor: colorScheme.surface,
                  indicatorColor: colorScheme.primary,
                  iconColorSelected: colorScheme.primary,
                  iconColor: colorScheme.onSurface.withValues(alpha: 0.55),
                  dividerColor: colorScheme.outline.withValues(alpha: 0.2),
                ),
                searchViewConfig: SearchViewConfig(
                  backgroundColor: colorScheme.surface,
                  buttonIconColor: colorScheme.onSurface,
                ),
                bottomActionBarConfig: const BottomActionBarConfig(
                  enabled: false,
                ),
                skinToneConfig: const SkinToneConfig(enabled: false),
              ),
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    widget.onChanged(widget.block.copyWith(emoji: selected));
  }

  void _clearEmoji() {
    widget.onChanged(widget.block.copyWith(clearEmoji: true));
  }

  Future<void> _addImage() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final files = await ImagePicker().pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (files.isEmpty) return;
      final storage = ref.read(localImageStorageProvider);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final saved = <String>[];
      for (var i = 0; i < files.length; i++) {
        final path = await storage.saveImage(
          source: File(files[i].path),
          folder: widget.imageFolder,
          fileName: '${widget.block.id}_${stamp}_$i',
        );
        saved.add(path);
      }
      widget.onChanged(
        widget.block.copyWith(
          imagePaths: [...widget.block.imagePaths, ...saved],
        ),
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _removeImage(String path) async {
    final next = widget.block.imagePaths.where((item) => item != path).toList();
    widget.onChanged(widget.block.copyWith(imagePaths: next));
    await ref.read(localImageStorageProvider).deleteIfExists(path);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final readOnly = _DocEditScope.readOnlyOf(context);
    final block = widget.block;
    final title = (block.title ?? '').trim().isEmpty
        ? 'Sin título'
        : block.title!.trim();
    final emoji = (block.emoji ?? '').trim();
    final hasEmoji = emoji.isNotEmpty;

    return AcrylicSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MetaHeader(
            children: [
              const _TypeChip(label: 'Texto', tone: _ChipTone.text),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
              widget.reorderHandle,
              _DocDeleteButton(
                tooltip: 'Eliminar texto',
                title: 'Eliminar texto',
                description:
                    'Se eliminará este bloque de texto y sus imágenes.',
                onConfirm: widget.onRemove,
              ),
            ],
          ),
          const SizedBox(height: _headerToFieldGap),
          Row(
            children: [
              if (hasEmoji || !readOnly)
                Tooltip(
                  message: readOnly
                      ? 'Emoji'
                      : hasEmoji
                      ? 'Cambiar emoji (mantener para quitar)'
                      : 'Elegir emoji',
                  child: Material(
                    color: colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: readOnly ? null : _pickEmoji,
                      onLongPress: readOnly || !hasEmoji ? null : _clearEmoji,
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: Center(
                          child: hasEmoji
                              ? Text(
                                  emoji,
                                  style: const TextStyle(fontSize: 26),
                                )
                              : Icon(
                                  Icons.emoji_emotions_outlined,
                                  color: colorScheme.onSurface.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (hasEmoji || !readOnly) const SizedBox(width: 10),
              Expanded(
                child: _BoundField(
                  key: ValueKey('text_title_${block.id}'),
                  label: 'Título',
                  initialValue: block.title ?? '',
                  onChanged: (value) {
                    final trimmed = value.trim();
                    widget.onChanged(
                      trimmed.isEmpty
                          ? block.copyWith(clearTitle: true)
                          : block.copyWith(title: value),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _contentController,
            focusNode: _contentFocus,
            minLines: 5,
            maxLines: 10,
            readOnly: readOnly,
            inputFormatters: const [_MarkdownBulletInputFormatter()],
            onChanged: readOnly ? null : (_) => _emitContent(),
            decoration: InputDecoration(
              labelText: 'Contenido',
              alignLabelWithHint: true,
              isDense: true,
              hintText: readOnly ? null : 'Escribe aquí…\n- Viñeta',
            ),
          ),
          const SizedBox(height: 12),
          if (block.imagePaths.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final path in block.imagePaths)
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          File(path),
                          width: 88,
                          height: 88,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 88,
                            height: 88,
                            color: colorScheme.surfaceContainerHighest,
                            child: const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                      if (!readOnly)
                        Positioned(
                          top: -8,
                          right: -8,
                          child: _DocDeleteButton(
                            tooltip: 'Eliminar imagen',
                            title: 'Eliminar imagen',
                            description:
                                'Se quitará esta imagen del bloque de texto.',
                            onConfirm: () => _removeImage(path),
                            icon: Icons.close_rounded,
                            iconSize: 16,
                            filledTonal: true,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (!readOnly)
            OutlinedButton.icon(
              onPressed: _picking ? null : _addImage,
              icon: _picking
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_picking ? 'Agregando…' : 'Agregar imágenes'),
            ),
        ],
      ),
    );
  }
}

/// Continúa viñetas markdown (`- ` / `* `) al pulsar Enter; sale con viñeta vacía.
class _MarkdownBulletInputFormatter extends TextInputFormatter {
  const _MarkdownBulletInputFormatter();

  static const _prefix = '- ';

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length != oldValue.text.length + 1) return newValue;
    final cursor = newValue.selection.baseOffset;
    if (cursor <= 0 || newValue.text[cursor - 1] != '\n') return newValue;

    final before = newValue.text.substring(0, cursor - 1);
    final lineStart = before.lastIndexOf('\n') + 1;
    final prevLine = before.substring(lineStart);
    final isBullet = prevLine.startsWith(_prefix) || prevLine.startsWith('* ');
    if (!isBullet) return newValue;

    if (prevLine == _prefix || prevLine == '* ') {
      final without = newValue.text.replaceRange(lineStart, cursor, '');
      return TextEditingValue(
        text: without,
        selection: TextSelection.collapsed(offset: lineStart),
      );
    }

    final withBullet = newValue.text.replaceRange(cursor, cursor, _prefix);
    return TextEditingValue(
      text: withBullet,
      selection: TextSelection.collapsed(offset: cursor + _prefix.length),
    );
  }
}

class _ProfileBlockPreview extends ConsumerWidget {
  const _ProfileBlockPreview({
    required this.onRemove,
    required this.reorderHandle,
  });

  final VoidCallback onRemove;
  final Widget reorderHandle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final detailAsync = ref.watch(userDetailProvider);

    return AcrylicSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MetaHeader(
            children: [
              const _TypeChip(label: 'Perfil', tone: _ChipTone.profile),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Datos del contacto',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
              reorderHandle,
              _DocDeleteButton(
                tooltip: 'Eliminar bloque',
                title: 'Eliminar perfil',
                description:
                    'Se quitará el bloque de perfil del documento. Tus datos en Configuración no se borran.',
                onConfirm: onRemove,
              ),
            ],
          ),
          const SizedBox(height: _headerToFieldGap),
          Text(
            'Se muestra el perfil guardado en Configuración.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 12),
          detailAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
            error: (_, _) => Text(
              'No se pudo cargar el perfil.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            data: (detail) {
              if (detail == null) {
                return Text(
                  'Completa tu perfil en Configuración para verlo aquí.',
                  style: theme.textTheme.bodyMedium,
                );
              }
              final name = [
                detail.firstName,
                detail.lastName,
              ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ');
              final lines = <String>[
                if (name.isNotEmpty) name,
                if ((detail.phone ?? '').trim().isNotEmpty) detail.phone!,
                if ((detail.email ?? '').trim().isNotEmpty) detail.email!,
                if ((detail.dni ?? '').trim().isNotEmpty) 'DNI ${detail.dni}',
                if ((detail.ruc ?? '').trim().isNotEmpty) 'RUC ${detail.ruc}',
              ];
              final photo = detail.photoPath;
              final hasPhoto = photo != null && File(photo).existsSync();

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundImage: hasPhoto ? FileImage(File(photo)) : null,
                    child: hasPhoto
                        ? null
                        : const Icon(Icons.person_outline_rounded),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: lines.isEmpty
                        ? Text(
                            'Perfil sin datos aún.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.55,
                              ),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final line in lines)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(line),
                                ),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodsBlockPreview extends ConsumerWidget {
  const _PaymentMethodsBlockPreview({
    required this.onRemove,
    required this.reorderHandle,
  });

  final VoidCallback onRemove;
  final Widget reorderHandle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final methodsAsync = ref.watch(paymentMethodsProvider);

    return AcrylicSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MetaHeader(
            children: [
              const _TypeChip(label: 'Pagos', tone: _ChipTone.payment),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Medios de pago',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
              reorderHandle,
              _DocDeleteButton(
                tooltip: 'Eliminar bloque',
                title: 'Eliminar medios de pago',
                description:
                    'Se quitará este bloque del documento. Tus medios en Configuración no se borran.',
                onConfirm: onRemove,
              ),
            ],
          ),
          const SizedBox(height: _headerToFieldGap),
          Text(
            'Se listan los medios activos de Configuración.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 12),
          methodsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
            error: (_, _) => Text(
              'No se pudieron cargar los medios de pago.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            data: (methods) {
              if (methods.isEmpty) {
                return Text(
                  'Aún no hay medios de pago. Agrégalos en Configuración.',
                  style: theme.textTheme.bodyMedium,
                );
              }
              return Column(
                children: [
                  for (final method in methods) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(switch (PaymentMethodType.fromCode(method.type)) {
                          PaymentMethodType.yape => Icons.qr_code_2_rounded,
                          PaymentMethodType.plin => Icons.bolt_rounded,
                          PaymentMethodType.bankAccount =>
                            Icons.account_balance_outlined,
                        }, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                method.name,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                _paymentSubtitle(method),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.65,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (method != methods.last) const SizedBox(height: 10),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  String _paymentSubtitle(PaymentMethod method) {
    final type = PaymentMethodType.fromCode(method.type);
    final extra = switch (type) {
      PaymentMethodType.yape ||
      PaymentMethodType.plin => method.phone ?? 'Sin teléfono',
      PaymentMethodType.bankAccount => [
        if (method.accountNumber != null) 'Cuenta ${method.accountNumber}',
        if (method.interbankNumber != null) 'CCI ${method.interbankNumber}',
      ].join(' · '),
    };
    return '${type.label}${extra.isEmpty ? '' : ' · $extra'}';
  }
}

class _TableBlock extends StatelessWidget {
  const _TableBlock({
    required this.table,
    required this.defaultUnit,
    required this.onChanged,
    required this.onRemove,
    required this.reorderHandle,
    this.tableKey,
    this.renameKey,
    this.menuKey,
  });

  final ProformaTableBlock table;
  final MeasureUnit defaultUnit;
  final ValueChanged<ProformaBlock> onChanged;
  final VoidCallback onRemove;
  final Widget reorderHandle;

  /// Key del tutorial para resaltar la primera tabla completa.
  final GlobalKey? tableKey;

  /// Key del tutorial para el lápiz que renombra la primera tabla.
  final GlobalKey? renameKey;

  /// Key del tutorial para el menú ⋯ de la primera sección.
  final GlobalKey? menuKey;

  Future<void> _rename(BuildContext context) async {
    final name = await _askName(
      context,
      title: 'Nombre de la tabla',
      label: 'Nombre',
      initial: table.name,
    );
    if (name != null) onChanged(table.copyWith(name: name));
  }

  void _updateSection(ProformaSection section) {
    onChanged(
      table.copyWith(
        sections: [
          for (final item in table.sections)
            if (item.id == section.id) section else item,
        ],
      ),
    );
  }

  void _setRows(List<ProformaTableRow> rows) {
    onChanged(table.copyWith(rows: rows));
  }

  void _addSection() {
    final section = ProformaSection.create();
    _PendingFieldFocus.request('sec_desc_${section.id}');
    onChanged(table.copyWith(sections: [...table.sections, section]));
  }

  void _removeSection(String sectionId) {
    onChanged(
      table.copyWith(
        sections: table.sections.where((s) => s.id != sectionId).toList(),
      ),
    );
  }

  void _addSum() {
    if (!ProformaTotals.canAddSum(table.rows)) return;
    final isChain = ProformaTotals.hasAnySum(table.rows);
    final sum = ProformaSumRow.create(
      targetId: table.id,
      target: isChain ? ProformaSumTarget.chain : ProformaSumTarget.table,
    );
    _PendingFieldFocus.request('sum_label_${sum.id}');
    _setRows([...table.rows, sum]);
  }

  Future<void> _addDiscount(BuildContext context) async {
    if (!ProformaTotals.canAddDiscount(table.rows)) return;
    final sum = table.rows.whereType<ProformaSumRow>().lastOrNull;
    if (sum == null) return;
    final base = ProformaTotals.sumValue(
      sum: sum,
      sections: table.sections,
      rows: table.rows,
    );
    final amount = await _askDiscountAmount(context, baseAmount: base);
    if (amount == null) return;
    final discount = ProformaDiscountRow.create(amount: amount);
    _PendingFieldFocus.request('disc_label_${discount.id}');
    _setRows([...table.rows, discount]);
  }

  List<_AddAction> _actions() {
    final actions = <_AddAction>[
      _AddAction(
        id: 'section',
        label: 'Sección',
        icon: Icons.view_agenda_outlined,
      ),
    ];

    final canSumScope =
        ProformaTotals.tableHasSummableScope(table.sections) ||
        ProformaTotals.hasAnySum(table.rows);
    if (canSumScope && ProformaTotals.canAddSum(table.rows)) {
      actions.add(
        _AddAction(
          id: 'sum',
          label: ProformaTotals.hasAnySum(table.rows)
              ? 'Suma neta'
              : 'Suma de tabla',
          icon: Icons.functions_rounded,
        ),
      );
    }
    if (ProformaTotals.canAddDiscount(table.rows)) {
      actions.add(
        const _AddAction(
          id: 'discount',
          label: 'Descuento',
          icon: Icons.percent_rounded,
        ),
      );
    }
    return actions;
  }

  Future<void> _onAction(BuildContext context, String id) async {
    switch (id) {
      case 'rename':
        await _rename(context);
      case 'section':
        _addSection();
      case 'sum':
        _addSum();
      case 'discount':
        await _addDiscount(context);
      case 'delete':
        await _confirmDelete(
          context,
          title: 'Eliminar tabla',
          description:
              'Se eliminará la tabla y todo su contenido (secciones, ítems, sumas y descuentos).',
          onConfirm: onRemove,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = table.name.trim().isEmpty ? 'Sin nombre' : table.name.trim();
    final actions = [
      _renameAction,
      ..._actions(),
      _deleteAction('Eliminar tabla'),
    ];

    return AcrylicSurface(
      key: tableKey,
      padding: const EdgeInsets.all(16),
      child: _CollapseHost(
        key: ValueKey('table_${table.id}'),
        initiallyExpanded: true,
        headerBuilder: (context, expanded, toggle) {
          return _BlockHeader(
            chip: const _TypeChip(label: 'Tabla', tone: _ChipTone.table),
            title: title,
            titleStyle: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            expanded: expanded,
            onToggle: toggle,
            onRename: () => _rename(context),
            renameKey: renameKey,
            trailing: [
              reorderHandle,
              _AddMenuButton(
                tooltip: 'Más opciones de la tabla',
                items: actions,
                onSelected: (id) => _onAction(context, id),
              ),
            ],
          );
        },
        body: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final section in table.sections) ...[
                _SectionBlock(
                  menuKey: section.id == table.sections.first.id
                      ? menuKey
                      : null,
                  section: section,
                  defaultUnit: defaultUnit,
                  onChanged: _updateSection,
                  onRemove: () => _removeSection(section.id),
                ),
                const SizedBox(height: 12),
              ],
              if (!_DocEditScope.readOnlyOf(context)) ...[
                _AddTextButton(
                  label: 'Agregar sección',
                  onPressed: _addSection,
                ),
                const SizedBox(height: 12),
              ],
              ..._financeOnlyRows(
                rows: table.rows,
                sections: table.sections,
                onRowsChanged: _setRows,
                indent: 0,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionBlock extends StatelessWidget {
  const _SectionBlock({
    this.menuKey,
    required this.section,
    required this.defaultUnit,
    required this.onChanged,
    required this.onRemove,
  });

  /// Key del tutorial para el menú ⋯ de la sección.
  final GlobalKey? menuKey;

  final ProformaSection section;
  final MeasureUnit defaultUnit;
  final ValueChanged<ProformaSection> onChanged;
  final VoidCallback onRemove;

  Future<void> _rename(BuildContext context) async {
    final text = await _askName(
      context,
      title: 'Descripción de la sección',
      label: 'Descripción',
      initial: section.description,
    );
    if (text != null) onChanged(section.copyWith(description: text));
  }

  void _setRows(List<ProformaTableRow> rows) {
    onChanged(section.copyWith(rows: rows));
  }

  void _addItem() {
    if (section.usesSubsections) return;
    final item = ProformaItemRow.create(defaultUnit: defaultUnit.code);
    _PendingItemSheet.request(item.id);
    _setRows(ProformaTotals.insertItem(section.rows, item));
  }

  void _addSubsection() {
    if (section.usesItems) return;
    final subsection = ProformaSubsection.create();
    _PendingFieldFocus.request('sub_desc_${subsection.id}');
    onChanged(
      section.copyWith(subsections: [...section.subsections, subsection]),
    );
  }

  void _addSum() {
    if (!ProformaTotals.canAddSum(section.rows)) return;
    final isChain = ProformaTotals.hasAnySum(section.rows);
    final sum = ProformaSumRow.create(
      targetId: section.id,
      target: isChain ? ProformaSumTarget.chain : ProformaSumTarget.section,
    );
    _PendingFieldFocus.request('sum_label_${sum.id}');
    _setRows([...section.rows, sum]);
  }

  Future<void> _addDiscount(BuildContext context) async {
    if (!ProformaTotals.canAddDiscount(section.rows)) return;
    final sum = section.rows.whereType<ProformaSumRow>().lastOrNull;
    if (sum == null) return;
    final base = ProformaTotals.sumValue(
      sum: sum,
      section: section,
      rows: section.rows,
    );
    final amount = await _askDiscountAmount(context, baseAmount: base);
    if (amount == null) return;
    final discount = ProformaDiscountRow.create(amount: amount);
    _PendingFieldFocus.request('disc_label_${discount.id}');
    _setRows([...section.rows, discount]);
  }

  List<_AddAction> _actions() {
    final hasScopeItems = section.usesSubsections
        ? section.subsections.any(
            (sub) => sub.rows.any((row) => row is ProformaItemRow),
          )
        : section.usesItems;

    final actions = <_AddAction>[];

    if (section.usesSubsections) {
      actions.add(
        const _AddAction(
          id: 'subsection',
          label: 'Subsección',
          icon: Icons.subdirectory_arrow_right_rounded,
        ),
      );
      if ((hasScopeItems || ProformaTotals.hasAnySum(section.rows)) &&
          ProformaTotals.canAddSum(section.rows)) {
        actions.add(
          _AddAction(
            id: 'sum',
            label: ProformaTotals.hasAnySum(section.rows)
                ? 'Suma neta'
                : 'Suma de sección',
            icon: Icons.functions_rounded,
          ),
        );
      }
      if (ProformaTotals.canAddDiscount(section.rows)) {
        actions.add(
          const _AddAction(
            id: 'discount',
            label: 'Descuento',
            icon: Icons.percent_rounded,
          ),
        );
      }
      return actions;
    }

    actions.add(
      const _AddAction(id: 'item', label: 'Ítem', icon: Icons.notes_rounded),
    );
    if (section.isEmpty) {
      actions.add(
        const _AddAction(
          id: 'subsection',
          label: 'Subsección',
          icon: Icons.account_tree_outlined,
        ),
      );
    }
    if (section.usesItems) {
      actions.add(
        const _AddAction(
          id: 'wrap',
          label: 'Englobar en subsección',
          icon: Icons.wrap_text_rounded,
        ),
      );
    }
    if (hasScopeItems && ProformaTotals.canAddSum(section.rows)) {
      actions.add(
        _AddAction(
          id: 'sum',
          label: ProformaTotals.hasAnySum(section.rows) ? 'Suma neta' : 'Suma',
          icon: Icons.functions_rounded,
        ),
      );
    }
    if (ProformaTotals.canAddDiscount(section.rows)) {
      actions.add(
        const _AddAction(
          id: 'discount',
          label: 'Descuento',
          icon: Icons.percent_rounded,
        ),
      );
    }
    return actions;
  }

  Future<void> _onAction(BuildContext context, String id) async {
    switch (id) {
      case 'rename':
        await _rename(context);
      case 'delete':
        await _confirmDelete(
          context,
          title: 'Eliminar sección',
          description: 'Se eliminará la sección y todo su contenido interno.',
          onConfirm: onRemove,
        );
      case 'item':
        _addItem();
      case 'subsection':
        _addSubsection();
      case 'wrap':
        onChanged(section.wrapItemsInSubsection());
      case 'sum':
        _addSum();
      case 'discount':
        await _addDiscount(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = section.description.trim().isEmpty
        ? 'Sin título'
        : section.description.trim();
    final actions = [
      _renameAction,
      ..._actions(),
      _deleteAction('Eliminar sección'),
    ];
    final colorScheme = Theme.of(context).colorScheme;

    return _RenameOnCreate(
      id: 'sec_desc_${section.id}',
      onRun: () => _rename(context),
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(18),
        ),
        child: _CollapseHost(
          initiallyExpanded: true,
          headerBuilder: (context, expanded, toggle) {
            return _BlockHeader(
              title: title,
              titleColor: colorScheme.tertiary,
              titleMaxLines: 2,
              amount: _money(ProformaTotals.sectionRollupTotal(section)),
              expanded: expanded,
              onToggle: toggle,
              onRename: () => _rename(context),
              trailing: [
                _AddMenuButton(
                  buttonKey: menuKey,
                  sheetKey: menuKey == null ? null : OnboardingKeys.menuSheet,
                  tooltip: 'Más opciones de la sección',
                  items: actions,
                  onSelected: (id) => _onAction(context, id),
                ),
              ],
            );
          },
          body: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (section.usesSubsections) ...[
                  for (final sub in section.subsections) ...[
                    const SizedBox(height: 12),
                    _SubsectionBlock(
                      section: section,
                      subsection: sub,
                      defaultUnit: defaultUnit,
                      onChanged: (updated) {
                        onChanged(
                          section.copyWith(
                            subsections: [
                              for (final item in section.subsections)
                                if (item.id == updated.id) updated else item,
                            ],
                          ),
                        );
                      },
                      onRemove: () {
                        onChanged(
                          section.copyWith(
                            subsections: section.subsections
                                .where((item) => item.id != sub.id)
                                .toList(),
                          ),
                        );
                      },
                    ),
                  ],
                  ..._financeOnlyRows(
                    rows: section.rows,
                    section: section,
                    onRowsChanged: _setRows,
                    indent: _indentStep,
                  ),
                ] else ...[
                  ..._contentRows(
                    rows: section.rows,
                    section: section,
                    defaultUnit: defaultUnit,
                    onRowsChanged: _setRows,
                    onAddAnother: _addItem,
                    indent: _indentStep,
                  ),
                ],
                if (!section.usesSubsections &&
                    !_DocEditScope.readOnlyOf(context))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _AddTextButton(
                      label: 'Agregar ítem',
                      onPressed: _addItem,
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

class _SubsectionBlock extends StatelessWidget {
  const _SubsectionBlock({
    required this.section,
    required this.subsection,
    required this.defaultUnit,
    required this.onChanged,
    required this.onRemove,
  });

  final ProformaSection section;
  final ProformaSubsection subsection;
  final MeasureUnit defaultUnit;
  final ValueChanged<ProformaSubsection> onChanged;
  final VoidCallback onRemove;

  Future<void> _rename(BuildContext context) async {
    final text = await _askName(
      context,
      title: 'Descripción de la subsección',
      label: 'Descripción',
      initial: subsection.description,
    );
    if (text != null) onChanged(subsection.copyWith(description: text));
  }

  void _setRows(List<ProformaTableRow> rows) {
    onChanged(subsection.copyWith(rows: rows));
  }

  void _addItem() {
    final item = ProformaItemRow.create(defaultUnit: defaultUnit.code);
    _PendingItemSheet.request(item.id);
    _setRows(ProformaTotals.insertItem(subsection.rows, item));
  }

  void _addSum() {
    if (!ProformaTotals.canAddSum(subsection.rows)) return;
    final isChain = ProformaTotals.hasAnySum(subsection.rows);
    final sum = ProformaSumRow.create(
      targetId: subsection.id,
      target: isChain ? ProformaSumTarget.chain : ProformaSumTarget.subsection,
    );
    _PendingFieldFocus.request('sum_label_${sum.id}');
    _setRows([...subsection.rows, sum]);
  }

  Future<void> _addDiscount(BuildContext context) async {
    if (!ProformaTotals.canAddDiscount(subsection.rows)) return;
    final sum = subsection.rows.whereType<ProformaSumRow>().lastOrNull;
    if (sum == null) return;
    final base = ProformaTotals.sumValue(
      sum: sum,
      section: section,
      subsection: subsection,
      rows: subsection.rows,
    );
    final amount = await _askDiscountAmount(context, baseAmount: base);
    if (amount == null) return;
    final discount = ProformaDiscountRow.create(amount: amount);
    _PendingFieldFocus.request('disc_label_${discount.id}');
    _setRows([...subsection.rows, discount]);
  }

  List<_AddAction> _actions() {
    final hasItems = subsection.rows.any((row) => row is ProformaItemRow);
    final actions = <_AddAction>[
      const _AddAction(id: 'item', label: 'Ítem', icon: Icons.notes_rounded),
    ];
    if (hasItems && ProformaTotals.canAddSum(subsection.rows)) {
      actions.add(
        _AddAction(
          id: 'sum',
          label: ProformaTotals.hasAnySum(subsection.rows)
              ? 'Suma neta'
              : 'Suma',
          icon: Icons.functions_rounded,
        ),
      );
    }
    if (ProformaTotals.canAddDiscount(subsection.rows)) {
      actions.add(
        const _AddAction(
          id: 'discount',
          label: 'Descuento',
          icon: Icons.percent_rounded,
        ),
      );
    }
    return actions;
  }

  Future<void> _onAction(BuildContext context, String id) async {
    switch (id) {
      case 'rename':
        await _rename(context);
      case 'delete':
        await _confirmDelete(
          context,
          title: 'Eliminar subsección',
          description:
              'Se eliminará la subsección y sus ítems, sumas o descuentos.',
          onConfirm: onRemove,
        );
      case 'item':
        _addItem();
      case 'sum':
        _addSum();
      case 'discount':
        await _addDiscount(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = subsection.description.trim().isEmpty
        ? 'Sin título'
        : subsection.description.trim();
    final actions = [
      _renameAction,
      ..._actions(),
      _deleteAction('Eliminar subsección'),
    ];
    final colorScheme = Theme.of(context).colorScheme;

    return _RenameOnCreate(
      id: 'sub_desc_${subsection.id}',
      onRun: () => _rename(context),
      child: Container(
        margin: const EdgeInsets.only(left: _indentStep),
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
        ),
        child: _CollapseHost(
          initiallyExpanded: true,
          headerBuilder: (context, expanded, toggle) {
            return _BlockHeader(
              title: title,
              titleMaxLines: 2,
              onRename: () => _rename(context),
              amount: _money(
                ProformaTotals.subsectionRollupTotal(
                  section: section,
                  subsection: subsection,
                ),
              ),
              expanded: expanded,
              onToggle: toggle,
              trailing: [
                _AddMenuButton(
                  tooltip: 'Más opciones de la subsección',
                  items: actions,
                  onSelected: (id) => _onAction(context, id),
                ),
              ],
            );
          },
          body: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._contentRows(
                  rows: subsection.rows,
                  section: section,
                  subsection: subsection,
                  defaultUnit: defaultUnit,
                  onRowsChanged: _setRows,
                  onAddAnother: _addItem,
                  indent: _indentStep,
                ),
                if (!_DocEditScope.readOnlyOf(context))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _AddTextButton(
                      label: 'Agregar ítem',
                      onPressed: _addItem,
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

List<Widget> _contentRows({
  required List<ProformaTableRow> rows,
  required ProformaSection section,
  required MeasureUnit defaultUnit,
  required ValueChanged<List<ProformaTableRow>> onRowsChanged,
  required VoidCallback onAddAnother,
  required double indent,
  ProformaSubsection? subsection,
}) {
  return [
    for (final row in rows) ...[
      SizedBox(height: row is ProformaItemRow ? 0 : 7),
      if (row is ProformaItemRow)
        _ItemRow(
          key: ValueKey('item_${row.id}'),
          item: row,
          indent: indent,
          onAddAnother: onAddAnother,
          onChanged: (updated) {
            onRowsChanged([
              for (final item in rows)
                if (item.id == updated.id) updated else item,
            ]);
          },
          onRemove: () => onRowsChanged(ProformaTotals.removeRow(rows, row.id)),
        )
      else if (row is ProformaSumRow || row is ProformaDiscountRow)
        _FinanceRow(
          row: row,
          rows: rows,
          section: section,
          subsection: subsection,
          indent: indent,
          onChanged: (updated) {
            onRowsChanged([
              for (final item in rows)
                if (item.id == updated.id) updated else item,
            ]);
          },
          onRemove: () => onRowsChanged(ProformaTotals.removeRow(rows, row.id)),
        ),
    ],
  ];
}

List<Widget> _financeOnlyRows({
  required List<ProformaTableRow> rows,
  required ValueChanged<List<ProformaTableRow>> onRowsChanged,
  required double indent,
  ProformaSection? section,
  List<ProformaSection>? sections,
}) {
  final finance = rows.where(
    (row) => row is ProformaSumRow || row is ProformaDiscountRow,
  );
  return [
    for (final row in finance) ...[
      const SizedBox(height: 7),
      _FinanceRow(
        row: row,
        rows: rows,
        section: section,
        sections: sections,
        indent: indent,
        onChanged: (updated) {
          onRowsChanged([
            for (final item in rows)
              if (item.id == updated.id) updated else item,
          ]);
        },
        onRemove: () => onRowsChanged(ProformaTotals.removeRow(rows, row.id)),
      ),
    ],
  ];
}

/// Botón de texto claro para agregar contenido («Agregar ítem», etc.).
class _AddTextButton extends StatelessWidget {
  const _AddTextButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.add_rounded, size: 20),
        label: Text(label),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
      ),
    );
  }
}

/// Fila compacta de un ítem: descripción, cuenta y total. Al tocarla se abre
/// la hoja de edición.
class _ItemRow extends StatefulWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.onChanged,
    required this.onRemove,
    required this.onAddAnother,
    this.indent = 0,
  });

  final ProformaItemRow item;
  final ValueChanged<ProformaItemRow> onChanged;
  final VoidCallback onRemove;

  /// Crea otro ítem en la misma lista («Agregar y seguir»).
  final VoidCallback onAddAnother;
  final double indent;

  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  @override
  void initState() {
    super.initState();
    if (_PendingItemSheet.take(widget.item.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _DocEditScope.readOnlyOf(context)) return;
        _openSheet();
      });
    }
  }

  Future<void> _openSheet() async {
    final tutorial = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(tutorialProvider.notifier);
    final addAnother = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ItemEditSheet(
        item: widget.item,
        // Siempre la versión más reciente de los callbacks del padre.
        onChanged: (updated) => widget.onChanged(updated),
        onRemove: () => widget.onRemove(),
      ),
    );
    tutorial.notify(TutorialEvent.itemSheetClosed);
    if (addAnother == true && mounted) widget.onAddAnother();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final item = widget.item;
    final readOnly = _DocEditScope.readOnlyOf(context);
    final hasDescription = item.description.trim().isNotEmpty;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);

    return Padding(
      padding: EdgeInsets.only(left: widget.indent),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: colorScheme.onSurface.withValues(alpha: 0.12),
            ),
          ),
        ),
        child: InkWell(
          onTap: readOnly ? null : _openSheet,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasDescription
                            ? item.description.trim()
                            : 'Sin descripción',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: hasDescription ? null : muted,
                          fontStyle: hasDescription ? null : FontStyle.italic,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_stripTrailingZeros(item.quantity)} ${item.unit} × '
                        '${_money(item.unitPrice)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _money(item.total),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (!readOnly) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.edit_outlined, size: 18, color: muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hoja inferior para crear o editar un ítem con campos grandes y el total en
/// vivo. Los cambios se guardan al escribir; no hay botón de "guardar".
class _ItemEditSheet extends StatefulWidget {
  const _ItemEditSheet({
    required this.item,
    required this.onChanged,
    required this.onRemove,
  });

  final ProformaItemRow item;
  final ValueChanged<ProformaItemRow> onChanged;
  final VoidCallback onRemove;

  @override
  State<_ItemEditSheet> createState() => _ItemEditSheetState();
}

class _ItemEditSheetState extends State<_ItemEditSheet> {
  late ProformaItemRow _item = widget.item;
  late final TextEditingController _description = TextEditingController(
    text: _item.description,
  );
  late final TextEditingController _quantity = TextEditingController(
    text: _stripTrailingZeros(_item.quantity),
  );
  late final TextEditingController _price = TextEditingController(
    text: _item.unitPrice == 0 ? '' : _stripTrailingZeros(_item.unitPrice),
  );
  final FocusNode _descriptionFocus = FocusNode();
  late final bool _autofocus;

  @override
  void initState() {
    super.initState();
    // Con el tutorial activo el teclado no se abre solo: taparía la guía.
    final tutorialActive =
        ProviderScope.containerOf(
          context,
          listen: false,
        ).read(tutorialProvider).step !=
        null;
    _autofocus = _item.description.isEmpty && !tutorialActive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_autofocus) _descriptionFocus.requestFocus();
      TutorialEvents.notify(context, TutorialEvent.itemSheetOpened);
    });
  }

  @override
  void dispose() {
    _descriptionFocus.dispose();
    _description.dispose();
    _quantity.dispose();
    _price.dispose();
    super.dispose();
  }

  void _set(ProformaItemRow next) {
    setState(() => _item = next);
    widget.onChanged(next);
  }

  double? _parse(String value) {
    final text = value.trim().replaceAll(',', '.');
    if (text.isEmpty) return 0;
    return double.tryParse(text);
  }

  void _step(double delta) {
    final next = (_item.quantity + delta).clamp(0, 1000000000).toDouble();
    _quantity.text = _stripTrailingZeros(next);
    _set(_item.copyWith(quantity: next));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final numberFormatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];
    const numberKeyboard = TextInputType.numberWithOptions(decimal: true);

    return Padding(
      // Respeta el teclado y, sin teclado, la barra de navegación del sistema.
      padding: EdgeInsets.only(
        bottom: math.max(
          MediaQuery.viewInsetsOf(context).bottom,
          MediaQuery.viewPaddingOf(context).bottom,
        ),
      ),
      child: Container(
        key: OnboardingKeys.itemSheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Datos del ítem',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        _DocDeleteButton(
                          tooltip: 'Eliminar ítem',
                          title: 'Eliminar ítem',
                          description: 'Se eliminará este ítem de la lista.',
                          onConfirm: () {
                            Navigator.of(context).pop(false);
                            widget.onRemove();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    TextField(
                      controller: _description,
                      focusNode: _descriptionFocus,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      style: theme.textTheme.titleMedium,
                      decoration: const InputDecoration(
                        labelText: '¿Qué trabajo es?',
                      ),
                      onChanged: (value) =>
                          _set(_item.copyWith(description: value)),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _StepperButton(
                          icon: Icons.remove_rounded,
                          tooltip: 'Menos',
                          onPressed: () => _step(-1),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _quantity,
                            keyboardType: numberKeyboard,
                            inputFormatters: numberFormatters,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Cantidad',
                            ),
                            onChanged: (value) {
                              final parsed = _parse(value);
                              if (parsed == null) return;
                              _set(_item.copyWith(quantity: parsed));
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        _StepperButton(
                          icon: Icons.add_rounded,
                          tooltip: 'Más',
                          onPressed: () => _step(1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final unit in MeasureUnit.values)
                          ChoiceChip(
                            label: Text(unit.code),
                            selected: _item.unit == unit.code,
                            onSelected: (_) =>
                                _set(_item.copyWith(unit: unit.code)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _price,
                      keyboardType: numberKeyboard,
                      inputFormatters: numberFormatters,
                      style: theme.textTheme.titleMedium,
                      decoration: InputDecoration(
                        labelText: 'Precio por ${_item.unit}',
                        hintText: '0.00',
                      ),
                      onChanged: (value) {
                        final parsed = _parse(value);
                        if (parsed == null) return;
                        _set(_item.copyWith(unitPrice: parsed));
                      },
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.6,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_stripTrailingZeros(_item.quantity)} ${_item.unit}'
                            ' × ${_money(_item.unitPrice)}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.7,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          _money(_item.total),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          child: const Text('Agregar y seguir'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          child: const Text('Listo'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        minimumSize: const Size(52, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}

class _FinanceRow extends StatelessWidget {
  const _FinanceRow({
    required this.row,
    required this.rows,
    required this.onChanged,
    required this.onRemove,
    this.section,
    this.sections,
    this.subsection,
    this.indent = 0,
  });

  final ProformaTableRow row;
  final List<ProformaTableRow> rows;
  final ProformaSection? section;
  final List<ProformaSection>? sections;
  final ProformaSubsection? subsection;
  final ValueChanged<ProformaTableRow> onChanged;
  final VoidCallback onRemove;
  final double indent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (row is ProformaSumRow) {
      final sum = row as ProformaSumRow;
      final value = ProformaTotals.sumValue(
        sum: sum,
        section: section,
        subsection: subsection,
        sections: sections,
        rows: rows,
      );
      final chipLabel = switch (sum.target) {
        ProformaSumTarget.chain => 'Suma neta',
        ProformaSumTarget.table => 'Suma de tabla',
        ProformaSumTarget.section => 'Suma de sección',
        ProformaSumTarget.subsection => 'Suma',
      };

      return Padding(
        padding: EdgeInsets.only(left: indent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MetaHeader(
              children: [
                _TypeChip(label: chipLabel, tone: _ChipTone.sum),
                const Spacer(),
                Text(
                  _money(value),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                _DocDeleteButton(
                  tooltip: 'Eliminar suma',
                  title: 'Eliminar suma',
                  description: 'Se eliminará esta fila de suma.',
                  onConfirm: onRemove,
                  icon: Icons.close_rounded,
                  iconSize: 20,
                ),
              ],
            ),
            const SizedBox(height: _headerToFieldGap),
            _BoundField(
              key: ValueKey('sum_label_${sum.id}'),
              label: 'Etiqueta',
              initialValue: sum.label,
              onChanged: (value) => onChanged(sum.copyWith(label: value)),
            ),
          ],
        ),
      );
    }

    final discount = row as ProformaDiscountRow;
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MetaHeader(
            children: [
              const _TypeChip(label: 'Descuento', tone: _ChipTone.discount),
              const Spacer(),
              Text(
                '-${_money(discount.amount)}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.error,
                ),
              ),
              _DocDeleteButton(
                tooltip: 'Eliminar descuento',
                title: 'Eliminar descuento',
                description: 'Se eliminará esta fila de descuento.',
                onConfirm: onRemove,
                icon: Icons.close_rounded,
                iconSize: 20,
              ),
            ],
          ),
          const SizedBox(height: _headerToFieldGap),
          _BoundField(
            key: ValueKey('disc_label_${discount.id}'),
            label: 'Etiqueta',
            initialValue: discount.label,
            onChanged: (value) => onChanged(discount.copyWith(label: value)),
          ),
        ],
      ),
    );
  }
}

enum _ChipTone {
  table,
  section,
  subsection,
  item,
  sum,
  discount,
  text,
  profile,
  payment,
}

/// Cabecera de fila/bloque con altura fija para no colapsar en solo lectura.
class _MetaHeader extends StatelessWidget {
  const _MetaHeader({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _metaHeaderHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: children,
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.label, required this.tone});

  final String label;
  final _ChipTone tone;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = switch (tone) {
      _ChipTone.table => colorScheme.primary,
      _ChipTone.section => colorScheme.tertiary,
      _ChipTone.subsection => colorScheme.secondary,
      _ChipTone.item => colorScheme.outline,
      _ChipTone.sum => colorScheme.primary,
      _ChipTone.discount => colorScheme.error,
      _ChipTone.text => colorScheme.secondary,
      _ChipTone.profile => colorScheme.tertiary,
      _ChipTone.payment => colorScheme.primary,
    };

    return Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: color,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.3,
      ),
    );
  }
}

class _BlockHeader extends StatelessWidget {
  const _BlockHeader({
    this.chip,
    required this.title,
    required this.expanded,
    required this.onToggle,
    this.amount,
    this.titleStyle,
    this.titleColor,
    this.titleMaxLines = 1,
    this.onRename,
    this.renameKey,
    this.trailing = const [],
  });

  final Widget? chip;
  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final TextStyle? titleStyle;
  final Color? titleColor;
  final int titleMaxLines;

  /// Si existe, se muestra un lápiz junto al título para cambiar el nombre.
  final VoidCallback? onRename;
  final GlobalKey? renameKey;

  /// Subtotal opcional que se muestra a la derecha del título.
  final String? amount;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canRename = onRename != null && !_DocEditScope.readOnlyOf(context);
    final baseStyle =
        titleStyle ??
        theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: titleColor,
        );

    return Row(
      children: [
        const SizedBox(width: 8),
        if (chip != null) ...[chip!, const SizedBox(width: 8)],
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              key: renameKey,
              borderRadius: BorderRadius.circular(8),
              onTap: canRename ? onRename : onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  title,
                  maxLines: titleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: baseStyle?.copyWith(
                    decoration: canRename ? TextDecoration.underline : null,
                    decorationStyle: TextDecorationStyle.dotted,
                    decorationColor: (titleColor ?? theme.colorScheme.onSurface)
                        .withValues(alpha: 0.5),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (amount != null) ...[
          const SizedBox(width: 6),
          Text(
            amount!,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        ...trailing,
      ],
    );
  }
}

class _CollapseHost extends StatefulWidget {
  const _CollapseHost({
    super.key,
    required this.initiallyExpanded,
    required this.headerBuilder,
    required this.body,
  });

  final bool initiallyExpanded;
  final Widget Function(
    BuildContext context,
    bool expanded,
    VoidCallback toggle,
  )
  headerBuilder;
  final Widget body;

  @override
  State<_CollapseHost> createState() => _CollapseHostState();
}

class _CollapseHostState extends State<_CollapseHost> {
  late bool _expanded = widget.initiallyExpanded;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.headerBuilder(context, _expanded, _toggle),
        if (_expanded) widget.body,
      ],
    );
  }
}

const _renameAction = _AddAction(
  id: 'rename',
  label: 'Cambiar nombre',
  icon: Icons.edit_outlined,
);

_AddAction _deleteAction(String label) => _AddAction(
  id: 'delete',
  label: label,
  icon: Icons.delete_outline_rounded,
  destructive: true,
);

class _AddAction {
  const _AddAction({
    required this.id,
    required this.label,
    required this.icon,
    this.tutorialKey,
    this.destructive = false,
  });

  final String id;
  final String label;
  final IconData icon;

  /// Se pinta con el color de error (eliminar).
  final bool destructive;

  /// Key del tutorial para resaltar esta opción dentro del menú.
  final GlobalKey? tutorialKey;
}

class _AddMenuButton extends StatelessWidget {
  const _AddMenuButton({
    required this.items,
    required this.onSelected,
    required this.tooltip,
    this.buttonKey,
    this.sheetKey,
  });

  final List<_AddAction> items;
  final ValueChanged<String> onSelected;
  final String tooltip;
  final GlobalKey? buttonKey;

  /// Si existe, es el menú del tutorial: se notifica al abrirlo y se cierra
  /// solo al salir del paso informativo.
  final GlobalKey? sheetKey;

  Future<void> _open(BuildContext context) async {
    if (items.isEmpty) return;
    if (sheetKey != null) {
      TutorialEvents.notify(context, TutorialEvent.menuOpened);
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, ref, _) {
            if (sheetKey != null) {
              ref.listen<TutorialStep?>(
                tutorialProvider.select((s) => s.step),
                (previous, next) {
                  if (previous == TutorialStep.menuInfo &&
                      next != TutorialStep.menuInfo) {
                    Navigator.of(sheetContext).pop();
                  }
                },
              );
            }
            return SafeArea(
              child: Column(
                key: sheetKey,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final action in items)
                    ListTile(
                      key: action.tutorialKey,
                      leading: Icon(
                        action.icon,
                        color: action.destructive
                            ? Theme.of(sheetContext).colorScheme.error
                            : null,
                      ),
                      title: Text(
                        action.label,
                        style: action.destructive
                            ? TextStyle(
                                color: Theme.of(sheetContext).colorScheme.error,
                              )
                            : null,
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(action.id),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
    if (selected != null) onSelected(selected);
  }

  @override
  Widget build(BuildContext context) {
    if (_DocEditScope.readOnlyOf(context)) return const SizedBox.shrink();
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      onPressed: items.isEmpty ? null : () => _open(context),
      icon: const Icon(Icons.more_horiz_rounded),
    );
  }
}

class _DocDeleteButton extends StatelessWidget {
  const _DocDeleteButton({
    required this.tooltip,
    required this.title,
    required this.description,
    required this.onConfirm,
    this.icon = Icons.delete_outline_rounded,
    this.iconSize,
    this.filledTonal = false,
  });

  final String tooltip;
  final String title;
  final String description;
  final VoidCallback onConfirm;
  final IconData icon;
  final double? iconSize;
  final bool filledTonal;

  @override
  Widget build(BuildContext context) {
    if (_DocEditScope.readOnlyOf(context)) return const SizedBox.shrink();

    final iconWidget = Icon(icon, size: iconSize);
    void handlePressed() => _confirmDelete(
      context,
      title: title,
      description: description,
      onConfirm: onConfirm,
    );

    if (filledTonal) {
      return IconButton.filledTonal(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        onPressed: handlePressed,
        icon: iconWidget,
      );
    }

    return IconButton(
      tooltip: tooltip,
      onPressed: handlePressed,
      icon: iconWidget,
    );
  }
}

Future<double?> _askDiscountAmount(
  BuildContext context, {
  required double baseAmount,
}) {
  return showDialog<double>(
    context: context,
    builder: (dialogContext) {
      return _DiscountAmountDialog(baseAmount: baseAmount);
    },
  );
}

enum _DiscountMode { fixed, percent }

class _DiscountAmountDialog extends StatefulWidget {
  const _DiscountAmountDialog({required this.baseAmount});

  final double baseAmount;

  @override
  State<_DiscountAmountDialog> createState() => _DiscountAmountDialogState();
}

class _DiscountAmountDialogState extends State<_DiscountAmountDialog> {
  final _controller = TextEditingController();
  _DiscountMode _mode = _DiscountMode.fixed;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = double.tryParse(_controller.text.replaceAll(',', '.'));
    if (raw == null || raw <= 0) return;
    final amount = _mode == _DiscountMode.fixed
        ? raw
        : (widget.baseAmount * raw / 100);
    Navigator.of(context).pop(amount);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Agregar descuento'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Base de suma: ${widget.baseAmount.toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          SegmentedButton<_DiscountMode>(
            segments: const [
              ButtonSegment(value: _DiscountMode.fixed, label: Text('Monto')),
              ButtonSegment(value: _DiscountMode.percent, label: Text('%')),
            ],
            selected: {_mode},
            onSelectionChanged: (value) {
              setState(() => _mode = value.first);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: InputDecoration(
              labelText: _mode == _DiscountMode.fixed
                  ? 'Monto a descontar'
                  : 'Porcentaje',
              suffixText: _mode == _DiscountMode.percent ? '%' : null,
            ),
            autofocus: true,
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Agregar')),
      ],
    );
  }
}

class _BoundField extends StatefulWidget {
  const _BoundField({
    super.key,
    required this.label,
    required this.initialValue,
    required this.onChanged,
  });

  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_BoundField> createState() => _BoundFieldState();
}

class _BoundFieldState extends State<_BoundField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    _focusNode = FocusNode();
    final key = widget.key;
    final fieldId = key is ValueKey<String> ? key.value : null;
    if (fieldId != null && _PendingFieldFocus.take(fieldId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_DocEditScope.readOnlyOf(context)) return;
        // Durante el tutorial el teclado no debe abrirse solo: tapa la guia.
        if (ProviderScope.containerOf(context).read(tutorialProvider).step !=
            null) {
          return;
        }
        _focusNode.requestFocus();
        Scrollable.ensureVisible(
          context,
          duration: AppMotion.fast,
          alignment: 0.2,
          curve: AppMotion.standard,
        );
      });
    }
  }

  @override
  void didUpdateWidget(covariant _BoundField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue &&
        widget.initialValue != _controller.text) {
      _controller.text = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final readOnly = _DocEditScope.readOnlyOf(context);
    return TextFormField(
      controller: _controller,
      focusNode: _focusNode,
      readOnly: readOnly,
      onChanged: readOnly ? null : widget.onChanged,
      decoration: InputDecoration(labelText: widget.label, isDense: true),
    );
  }
}

/// Ejecuta [onRun] una vez cuando el elemento se acaba de crear y alguien pidió
/// su foco con [_PendingFieldFocus] (p. ej. al agregar una sección nueva).
class _RenameOnCreate extends StatefulWidget {
  const _RenameOnCreate({
    required this.id,
    required this.onRun,
    required this.child,
  });

  final String id;
  final VoidCallback onRun;
  final Widget child;

  @override
  State<_RenameOnCreate> createState() => _RenameOnCreateState();
}

class _RenameOnCreateState extends State<_RenameOnCreate> {
  @override
  void initState() {
    super.initState();
    if (_PendingFieldFocus.take(widget.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _DocEditScope.readOnlyOf(context)) return;
        // Durante el tutorial no se abre solo: tapa la guía.
        if (ProviderScope.containerOf(context).read(tutorialProvider).step !=
            null) {
          return;
        }
        widget.onRun();
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Pide un texto corto (nombre de tabla, descripción de sección). Devuelve
/// null si se cancela.
Future<String?> _askName(
  BuildContext context, {
  required String title,
  required String label,
  required String initial,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final result = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(title: title, label: label, initial: initial),
  );
  container.read(tutorialProvider.notifier).notify(TutorialEvent.renameClosed);
  return result;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.initial,
  });

  final String title;
  final String label;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  late final bool _autofocus;

  @override
  void initState() {
    super.initState();
    _autofocus =
        ProviderScope.containerOf(
          context,
          listen: false,
        ).read(tutorialProvider).step ==
        null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) TutorialEvents.notify(context, TutorialEvent.renameOpened);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        key: OnboardingKeys.renameDialog,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 14),
            TextField(
              controller: _controller,
              autofocus: _autofocus,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(labelText: widget.label),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _save, child: const Text('Guardar')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _money(double value) => value.toStringAsFixed(2);

String _stripTrailingZeros(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}
