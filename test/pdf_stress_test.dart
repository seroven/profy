import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:profy/core/database/app_database.dart';
import 'package:profy/features/proformas/models/proforma_document.dart';
import 'package:profy/features/proformas/pdf/proforma_pdf_builder.dart';
import 'package:profy/features/proformas/pdf/proforma_pdf_context.dart';

Proforma _proforma(String doc, {String client = 'Cliente', String? phone}) {
  final now = DateTime(2026, 12, 13);
  return Proforma(
    id: 1,
    enable: true,
    createdAt: now,
    updatedAt: now,
    userId: 1,
    code: 'PR-TEST',
    clientName: client,
    projectName: 'Proyecto',
    phone: phone,
    proformaDate: now,
    currency: 'PEN',
    status: 'finished',
    documentJson: doc,
  );
}

Map<String, dynamic> _item(String desc, {num qty = 1, num price = 10}) => {
  'id': 'r${desc.hashCode}${qty}_$price',
  'type': 'item',
  'description': desc,
  'quantity': qty,
  'unit': 'm2',
  'unitPrice': price,
};

Map<String, dynamic> _section(String name, List<Map<String, dynamic>> rows) => {
  'id': 's$name',
  'description': name,
  'subsections': [],
  'rows': rows,
};

String _doc(List<Map<String, dynamic>> blocks) =>
    jsonEncode({'blocks': blocks});

Map<String, dynamic> _table(List<Map<String, dynamic>> sections) => {
  'id': 't1',
  'type': 'table',
  'name': 'Tabla',
  'sections': sections,
  'rows': [],
};

Map<String, dynamic> _text(String content, {List<String> images = const []}) =>
    {
      'id': 'x1',
      'type': 'text',
      'title': 'Notas',
      'content': content,
      'imagePaths': images,
    };

/// Regresión: PDFs con bloques más altos que una página (antes lanzaban
/// PdfTooBigPageException y la app mostraba "No se pudo generar el PDF").
/// Límite conocido: una sola celda de tabla de más de una página no se puede partir.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cases = <String, String Function()>{
    for (final n in [20, 40, 60, 80, 120])
      'texto_${n}_lineas': () =>
          _doc([_text(List.generate(n, (i) => 'Linea $i de nota').join('\n'))]),
    for (final n in [5, 10, 20, 30, 45, 60])
      'tabla_1_seccion_${n}_items': () => _doc([
        _table([
          _section('A', [
            for (var j = 0; j < n; j++) _item('Item $j de la seccion'),
          ]),
        ]),
      ]),
    for (final n in [3, 6, 10, 15])
      'tabla_${n}_secciones_x5': () => _doc([
        _table([
          for (var i = 0; i < n; i++)
            _section('S$i', [for (var j = 0; j < 5; j++) _item('Item $j')]),
        ]),
      ]),
    'tabla_normal_mas_texto': () => _doc([
      _table([
        for (var i = 0; i < 4; i++)
          _section('S$i', [
            for (var j = 0; j < 4; j++) _item('Item $j de la seccion'),
          ]),
      ]),
      _text(List.generate(10, (i) => 'Nota $i').join('\n')),
    ]),
    'baseline': () => _doc([
      _table([
        _section('A', [_item('Pintura')]),
      ]),
    ]),
    'vacio': () => _doc([]),
    'texto_muy_largo_300_lineas': () =>
        _doc([_text(List.generate(300, (i) => 'Linea $i de nota').join('\n'))]),
    'texto_una_sola_linea_gigante': () => _doc([_text('palabra ' * 6000)]),
    'palabra_sin_espacios': () => _doc([_text('x' * 5000)]),
    'tabla_60_secciones': () => _doc([
      _table([
        for (var i = 0; i < 60; i++)
          _section('Seccion $i', [
            for (var j = 0; j < 6; j++) _item('Item $j de la seccion $i'),
          ]),
      ]),
    ]),
    'emoji_y_unicode': () => _doc([
      _table([
        _section('🔨 Obra ✅', [_item('Pintura 🎨 ñandú — “comillas” €')]),
      ]),
      _text('Texto con emoji 😀 y símbolos ≥ ≤ ✓'),
    ]),
    'numeros_extremos': () => _doc([
      _table([
        _section('A', [
          _item('x', qty: 1e15, price: 1e15),
          _item('y', qty: 0, price: 0),
          _item('z', qty: -5, price: -5),
        ]),
      ]),
    ]),
    'imagen_inexistente': () => _doc([
      _text('hola', images: ['/ruta/que/no/existe.jpg']),
    ]),
  };

  for (final entry in cases.entries) {
    test('pdf: ${entry.key}', () async {
      final doc = ProformaDocument.fromJsonString(entry.value());
      final context = ProformaPdfContext(
        proforma: _proforma(entry.value()),
        document: doc,
        companyName: 'SEIMA',
      );
      final bytes = await ProformaPdfBuilder().build(context);
      expect(bytes, isNotEmpty);
      // Cabecera de un PDF válido.
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
