import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/proforma_document.dart';
import '../../models/proforma_totals.dart';
import '../pdf_card.dart';
import '../proforma_pdf_theme.dart';

const _colWidths = {
  0: pw.FlexColumnWidth(3.2),
  1: pw.FlexColumnWidth(0.9),
  2: pw.FlexColumnWidth(0.8),
  3: pw.FlexColumnWidth(1.1),
  4: pw.FlexColumnWidth(1.1),
};

const double _sectionGap = 16;
const double _subsectionGap = 10;
const double _sectionFinanceGap = 10;

/// Borde completo de grilla (exterior + interior).
final _gridBorder = pw.TableBorder(
  left: const pw.BorderSide(color: ProformaPdfTheme.tableLine, width: 0.85),
  top: const pw.BorderSide(color: ProformaPdfTheme.tableLine, width: 0.85),
  right: const pw.BorderSide(color: ProformaPdfTheme.tableLine, width: 0.85),
  bottom: const pw.BorderSide(color: ProformaPdfTheme.tableLine, width: 0.85),
  horizontalInside: const pw.BorderSide(
    color: ProformaPdfTheme.tableLine,
    width: 0.85,
  ),
  verticalInside: const pw.BorderSide(
    color: ProformaPdfTheme.tableLine,
    width: 0.85,
  ),
);

enum _FinanceTone { nested, section, table }

/// Bloque tabla sin contorno exterior, como lista de widgets de primer nivel.
/// Conserva espaciado y sombreado para distinguir sección / subsección / tabla.
List<pw.Widget> buildTableBlockPdf(
  ProformaTableBlock table, {
  required String moneyPrefix,
}) {
  final title = table.name.trim().isEmpty ? 'Tabla' : table.name.trim();
  final tableFinance = _financeRows(
    rows: table.rows,
    sections: table.sections,
    moneyPrefix: moneyPrefix,
    tone: _FinanceTone.table,
  );

  if (table.sections.isEmpty && tableFinance.isEmpty) {
    return [
      pdfBlockCard(
        title: title,
        icon: PdfDrawnIcon.table,
        child: pw.Text('Sin secciones.', style: ProformaPdfTheme.caption()),
      ),
    ];
  }

  final body = <pw.Widget>[];
  for (var i = 0; i < table.sections.length; i++) {
    if (i > 0) body.add(pw.SizedBox(height: _sectionGap));
    body.addAll(_sectionContent(table.sections[i], moneyPrefix: moneyPrefix));
  }
  if (tableFinance.isNotEmpty) {
    if (table.sections.isNotEmpty) body.add(pw.SizedBox(height: _sectionGap));
    body.add(_financeOnlyGrid(tableFinance));
  }

  // Hijos sueltos: MultiPage corta entre secciones y las tablas se parten por
  // filas. Un solo Column no se puede partir si supera una página.
  return pdfBlockParts(title: title, icon: PdfDrawnIcon.table, children: body);
}

List<pw.Widget> _sectionContent(
  ProformaSection section, {
  required String moneyPrefix,
}) {
  final sectionTitle = section.description.trim().isEmpty
      ? 'Sección'
      : section.description.trim();

  final out = <pw.Widget>[];
  final sectionBanner = _fullBanner(sectionTitle, ProformaPdfTheme.sectionBg);

  if (section.usesSubsections) {
    if (section.subsections.isEmpty) out.add(sectionBanner);
    for (var i = 0; i < section.subsections.length; i++) {
      final sub = section.subsections[i];
      final subTitle = sub.description.trim().isEmpty
          ? 'Subsección'
          : sub.description.trim();

      if (i > 0) out.add(pw.SizedBox(height: _subsectionGap));
      out.addAll(
        _headedGrid(
          banners: [
            if (i == 0) sectionBanner,
            _fullBanner(subTitle, ProformaPdfTheme.subsectionBg),
          ],
          items: sub.rows.whereType<ProformaItemRow>().toList(),
          finance: _financeRows(
            rows: sub.rows,
            section: section,
            subsection: sub,
            moneyPrefix: moneyPrefix,
            tone: _FinanceTone.nested,
          ),
          moneyPrefix: moneyPrefix,
        ),
      );
    }

    final sectionFinance = _financeRows(
      rows: section.rows,
      section: section,
      moneyPrefix: moneyPrefix,
      tone: _FinanceTone.section,
    );
    if (sectionFinance.isNotEmpty) {
      out.add(pw.SizedBox(height: _sectionFinanceGap));
      out.add(_financeOnlyGrid(sectionFinance));
    }
  } else {
    out.addAll(
      _headedGrid(
        banners: [sectionBanner],
        items: section.rows.whereType<ProformaItemRow>().toList(),
        finance: _financeRows(
          rows: section.rows,
          section: section,
          moneyPrefix: moneyPrefix,
          tone: _FinanceTone.section,
        ),
        moneyPrefix: moneyPrefix,
      ),
    );
  }

  return out;
}

pw.Widget _fullBanner(String text, PdfColor background) {
  return pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 10),
    decoration: pw.BoxDecoration(
      color: background,
      border: pw.Border.all(color: ProformaPdfTheme.tableLine, width: 0.85),
    ),
    child: pw.Text(
      text,
      style: ProformaPdfTheme.body().copyWith(
        fontWeight: pw.FontWeight.bold,
        fontSize: 9.5,
      ),
    ),
  );
}

pw.Widget _grid(List<pw.TableRow> rows) {
  return pw.Table(
    border: _gridBorder,
    columnWidths: _colWidths,
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: rows,
  );
}

/// Banner(s) + cabecera de columnas + primera fila, en un contenedor que NO se
/// parte: si no caben al final de la página pasan juntos a la siguiente (nunca
/// queda un banner huérfano). El resto de filas va en otra tabla que sí se
/// parte entre páginas.
List<pw.Widget> _headedGrid({
  required List<pw.Widget> banners,
  required List<ProformaItemRow> items,
  required List<pw.TableRow> finance,
  required String moneyPrefix,
}) {
  final body = <pw.TableRow>[
    ..._itemRows(items, moneyPrefix: moneyPrefix),
    ...finance,
  ];

  return [
    _keepTogether(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          ...banners,
          _grid([_columnHeaderRow(), body.first]),
        ],
      ),
    ),
    if (body.length > 1) _grid(body.skip(1).toList()),
  ];
}

/// Filas de totales: pocas y juntas (no se parten).
pw.Widget _financeOnlyGrid(List<pw.TableRow> finance) {
  return _keepTogether(_grid(finance));
}

pw.TableRow _columnHeaderRow() {
  return pw.TableRow(
    decoration: const pw.BoxDecoration(color: ProformaPdfTheme.accent),
    children: [
      _cell('Descripción', style: ProformaPdfTheme.tableHeader()),
      _cell(
        'Cant.',
        style: ProformaPdfTheme.tableHeader(),
        align: pw.TextAlign.right,
      ),
      _cell(
        'Ud.',
        style: ProformaPdfTheme.tableHeader(),
        align: pw.TextAlign.center,
      ),
      _cell(
        'P. unit.',
        style: ProformaPdfTheme.tableHeader(),
        align: pw.TextAlign.right,
      ),
      _cell(
        'Total',
        style: ProformaPdfTheme.tableHeader(),
        align: pw.TextAlign.right,
      ),
    ],
  );
}

List<pw.TableRow> _itemRows(
  List<ProformaItemRow> items, {
  required String moneyPrefix,
}) {
  if (items.isEmpty) {
    return [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: ProformaPdfTheme.white),
        children: [
          _cell('Sin ítems.', style: ProformaPdfTheme.caption()),
          _cell(''),
          _cell(''),
          _cell(''),
          _cell(''),
        ],
      ),
    ];
  }

  return [
    for (var i = 0; i < items.length; i++)
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: ProformaPdfTheme.white),
        children: [
          _cell(
            items[i].description.trim().isEmpty
                ? '—'
                : items[i].description.trim(),
          ),
          _cell(pdfStripZeros(items[i].quantity), align: pw.TextAlign.right),
          _cell(items[i].unit, align: pw.TextAlign.center),
          _cell(
            pdfFormatMoney(items[i].unitPrice, prefix: moneyPrefix),
            align: pw.TextAlign.right,
          ),
          _cell(
            pdfFormatMoney(items[i].total, prefix: moneyPrefix),
            align: pw.TextAlign.right,
            style: ProformaPdfTheme.tableCell().copyWith(
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
  ];
}

List<pw.TableRow> _financeRows({
  required List<ProformaTableRow> rows,
  required String moneyPrefix,
  required _FinanceTone tone,
  ProformaSection? section,
  ProformaSubsection? subsection,
  List<ProformaSection>? sections,
}) {
  final sumBg = switch (tone) {
    _FinanceTone.section => ProformaPdfTheme.sectionSumBg,
    _FinanceTone.nested || _FinanceTone.table => ProformaPdfTheme.sumBg,
  };
  final discountBg = switch (tone) {
    _FinanceTone.section => ProformaPdfTheme.sectionDiscountBg,
    _FinanceTone.nested || _FinanceTone.table => ProformaPdfTheme.discountBg,
  };

  final result = <pw.TableRow>[];
  for (final row in rows) {
    if (row is ProformaSumRow) {
      final value = ProformaTotals.sumValue(
        sum: row,
        section: section,
        subsection: subsection,
        sections: sections,
        rows: rows,
      );
      final label = row.label.trim().isEmpty ? 'Suma' : row.label.trim();
      result.add(
        _financeTableRow(
          label: label,
          amount: pdfFormatMoney(value, prefix: moneyPrefix),
          background: sumBg,
          emphasize: true,
        ),
      );
    } else if (row is ProformaDiscountRow) {
      final label = row.label.trim().isEmpty ? 'Descuento' : row.label.trim();
      result.add(
        _financeTableRow(
          label: label,
          amount: '-${pdfFormatMoney(row.amount, prefix: moneyPrefix)}',
          background: discountBg,
          emphasize: false,
        ),
      );
    }
  }
  return result;
}

pw.TableRow _financeTableRow({
  required String label,
  required String amount,
  required PdfColor background,
  required bool emphasize,
}) {
  final style = ProformaPdfTheme.body().copyWith(
    fontWeight: emphasize ? pw.FontWeight.bold : pw.FontWeight.normal,
    fontSize: 9.5,
  );
  return pw.TableRow(
    decoration: pw.BoxDecoration(color: background),
    children: [
      _cell(label, style: style),
      _cell('', background: background),
      _cell('', background: background),
      _cell('', background: background),
      _cell(amount, style: style, align: pw.TextAlign.right),
    ],
  );
}

pw.Widget _cell(
  String text, {
  pw.TextStyle? style,
  pw.TextAlign align = pw.TextAlign.left,
  PdfColor? background,
}) {
  final child = pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 7),
    child: pw.Text(
      text,
      textAlign: align,
      style: style ?? ProformaPdfTheme.tableCell(),
    ),
  );
  if (background == null) return child;
  return pw.Container(color: background, child: child);
}

/// Ancho útil de la página A4 (595.27) menos los márgenes laterales (36 + 36).
const double _contentWidth = 595.27 - 72;

/// Envuelve [child] para que `MultiPage` lo trate como un bloque que no se
/// parte: si no cabe al final de la página, pasa completo a la siguiente.
///
/// En `pdf` solo los `Flex` verticales, `Table`, `Text` con
/// `TextOverflow.span`, etc. se pueden partir, y `Padding`/`Container`/
/// `SizedBox` heredan esa capacidad de su hijo. Un `Row` horizontal nunca se
/// parte; el `SizedBox` interior fija el ancho para no depender de `Expanded`.
pw.Widget _keepTogether(pw.Widget child) {
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [pw.SizedBox(width: _contentWidth, child: child)],
  );
}
