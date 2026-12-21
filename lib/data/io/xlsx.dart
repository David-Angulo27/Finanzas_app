import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../core/local_date.dart';

/// Número para una celda de Excel, ya como texto decimal ("45000",
/// "-12.5"). Se arma desde enteros (unidades mínimas): nunca pasa por
/// `double`.
final class XlsxNumber {
  const XlsxNumber(this.text);

  final String text;
}

/// Lectura y escritura mínima de archivos .xlsx (Office Open XML), sin
/// librerías con licencia: un .xlsx es un ZIP con archivos XML.
///
/// Escribe una hoja con encabezado en negrita, textos, números y fechas
/// reales (Excel puede ordenarlas y filtrarlas). Lee la primera hoja de
/// cualquier libro: textos compartidos o en línea, números, booleanos y
/// fechas (según el formato de la celda).
abstract final class Xlsx {
  /// Días entre el 30/12/1899 (día 0 de Excel) y el 01/01/1970.
  static const _epochOffset = 25569;

  /// Fecha → número de serie de Excel (en UTC: sin horario de verano).
  static int serialOf(LocalDate date) =>
      DateTime.utc(
        date.year,
        date.month,
        date.day,
      ).difference(DateTime.utc(1970)).inDays +
      _epochOffset;

  /// Número de serie de Excel → fecha (se ignora la hora).
  static LocalDate dateOfSerial(int serial) {
    final d = DateTime.utc(1970).add(Duration(days: serial - _epochOffset));
    return LocalDate(d.year, d.month, d.day);
  }

  // ------------------------------------------------------------- Escritura

  /// [rows]: la primera es el encabezado. Cada celda es `String`,
  /// [XlsxNumber], [LocalDate] o `null` (vacía).
  static List<int> encode(List<List<Object?>> rows, {String sheet = 'Datos'}) {
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add('[Content_Types].xml', _contentTypes);
    add('_rels/.rels', _rootRels);
    add('xl/workbook.xml', _workbook(sheet));
    add('xl/_rels/workbook.xml.rels', _workbookRels);
    add('xl/styles.xml', _styles);
    add('xl/worksheets/sheet1.xml', _sheet(rows));
    return ZipEncoder().encode(archive)!;
  }

  static String _sheet(List<List<Object?>> rows) {
    final b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main">',
      );
    if (rows.isNotEmpty) {
      // Encabezado fijo al desplazarse.
      b.write(
        '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" '
        'topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>',
      );
    }
    b.write('<sheetData>');
    for (final (r, row) in rows.indexed) {
      b.write('<row r="${r + 1}">');
      for (final (c, value) in row.indexed) {
        final ref = '${columnName(c)}${r + 1}';
        final header = r == 0 ? ' s="2"' : '';
        switch (value) {
          case null:
            break;
          case XlsxNumber(:final text):
            b.write('<c r="$ref"$header><v>${_escape(text)}</v></c>');
          case LocalDate():
            b.write('<c r="$ref" s="1"><v>${serialOf(value)}</v></c>');
          default:
            b.write(
              '<c r="$ref" t="inlineStr"$header><is><t xml:space="preserve">'
              '${_escape('$value')}</t></is></c>',
            );
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData>');
    if (rows.isNotEmpty && rows.first.isNotEmpty) {
      b.write(
        '<autoFilter ref="A1:${columnName(rows.first.length - 1)}'
        '${rows.length}"/>',
      );
    }
    b.write('</worksheet>');
    return b.toString();
  }

  /// 0 → A, 25 → Z, 26 → AA.
  static String columnName(int index) {
    var n = index + 1;
    final chars = <String>[];
    while (n > 0) {
      final rem = (n - 1) % 26;
      chars.insert(0, String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    return chars.join();
  }

  /// A → 0, AA → 26.
  static int columnIndex(String letters) {
    var n = 0;
    for (final code in letters.codeUnits) {
      n = n * 26 + (code - 64);
    }
    return n - 1;
  }

  static String _escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      // Caracteres de control no permitidos en XML 1.0.
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

  static const _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/'
      'content-types">'
      '<Default Extension="rels" ContentType="application/'
      'vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/'
      'vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="'
      'application/vnd.openxmlformats-officedocument.spreadsheetml.'
      'worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/'
      'vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
      'relationships"><Relationship Id="rId1" Type="http://schemas.'
      'openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="xl/workbook.xml"/></Relationships>';

  static String _workbook(String sheet) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/'
      'main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/'
      'relationships"><sheets><sheet name="${_escape(sheet)}" sheetId="1" '
      'r:id="rId1"/></sheets></workbook>';

  static const _workbookRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
      'relationships"><Relationship Id="rId1" Type="http://schemas.'
      'openxmlformats.org/officeDocument/2006/relationships/worksheet" '
      'Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://'
      'schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/></Relationships>';

  /// Estilos: 0 normal · 1 fecha dd/mm/aaaa · 2 encabezado en negrita.
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/'
      '2006/main">'
      '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/>'
      '</numFmts>'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
      '</border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
      'borderId="0"/></cellStyleXfs>'
      '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" '
      'xfId="0"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" '
      'xfId="0" applyNumberFormat="1"/><xf numFmtId="0" fontId="1" fillId="0" '
      'borderId="0" xfId="0" applyFont="1"/></cellXfs>'
      '</styleSheet>';

  // --------------------------------------------------------------- Lectura

  /// Primera hoja como filas de texto. Las celdas con formato de fecha se
  /// devuelven como ISO ("2026-11-26"); los números, tal como los guarda
  /// Excel ("45000", "12.5"). Lanza [FormatException] si no es un .xlsx.
  static List<List<String>> decode(List<int> bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const FormatException(_invalid);
    }
    try {
      return _rows(archive);
    } on FormatException catch (e) {
      // Un texto que no es UTF-8 también lanza FormatException, con un
      // mensaje técnico: se cambia por el de siempre.
      if (e.message == _invalid) rethrow;
      throw const FormatException(_invalid);
    } on Object {
      // Un .xlsx con la estructura rota (XML cortado, hoja sin relación…).
      throw const FormatException(_invalid);
    }
  }

  static const _invalid = 'El archivo no es un Excel (.xlsx) válido.';

  static List<List<String>> _rows(Archive archive) {
    String? read(String name) {
      final file = archive.findFile(name);
      if (file == null) return null;
      return utf8.decode(file.content as List<int>);
    }

    final sheetPath = _firstSheetPath(read);
    final sheetXml = sheetPath == null ? null : read(sheetPath);
    if (sheetXml == null) throw const FormatException(_invalid);
    final shared = _sharedStrings(read('xl/sharedStrings.xml'));
    final dateStyles = _dateStyles(read('xl/styles.xml'));

    final rows = <List<String>>[];
    final doc = XmlDocument.parse(sheetXml);
    for (final row in doc.findAllElements('row')) {
      final cells = <int, String>{};
      var next = 0;
      for (final c in row.findElements('c')) {
        final ref = c.getAttribute('r');
        final index = ref == null
            ? next
            : columnIndex(ref.replaceAll(RegExp(r'\d'), ''));
        next = index + 1;
        final type = c.getAttribute('t');
        final style = int.tryParse(c.getAttribute('s') ?? '');
        final v = c.getElement('v')?.innerText;
        final text = switch (type) {
          's' => shared.elementAtOrNull(int.tryParse(v ?? '') ?? -1) ?? '',
          'inlineStr' => c.findAllElements('t').map((t) => t.innerText).join(),
          'b' => v == '1' ? 'VERDADERO' : 'FALSO',
          'str' || 'e' => v ?? '',
          _ when v != null && style != null && dateStyles.contains(style) =>
            _serialToIso(v),
          _ => v ?? '',
        };
        cells[index] = text;
      }
      if (cells.values.every((t) => t.trim().isEmpty)) continue;
      final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
      rows.add([for (var i = 0; i < width; i++) cells[i] ?? '']);
    }
    return rows;
  }

  static String _serialToIso(String v) {
    final serial = double.tryParse(v);
    if (serial == null) return v;
    return dateOfSerial(serial.floor()).toIso();
  }

  static String? _firstSheetPath(String? Function(String) read) {
    final workbook = read('xl/workbook.xml');
    final rels = read('xl/_rels/workbook.xml.rels');
    if (workbook == null || rels == null) return 'xl/worksheets/sheet1.xml';
    final sheet = XmlDocument.parse(workbook).findAllElements('sheet').first;
    final id = sheet.attributes.firstWhere((a) => a.name.local == 'id').value;
    final rel = XmlDocument.parse(rels)
        .findAllElements('Relationship')
        .where((r) => r.getAttribute('Id') == id)
        .firstOrNull;
    final target = rel?.getAttribute('Target');
    if (target == null) return 'xl/worksheets/sheet1.xml';
    return target.startsWith('/') ? target.substring(1) : 'xl/$target';
  }

  static List<String> _sharedStrings(String? xml) {
    if (xml == null) return const [];
    return [
      for (final si in XmlDocument.parse(xml).findAllElements('si'))
        si.findAllElements('t').map((t) => t.innerText).join(),
    ];
  }

  /// Índices de estilo (cellXfs) cuyo formato es de fecha.
  static Set<int> _dateStyles(String? xml) {
    if (xml == null) return const {};
    final doc = XmlDocument.parse(xml);
    final custom = <int>{
      for (final f in doc.findAllElements('numFmt'))
        if (_looksLikeDate(f.getAttribute('formatCode') ?? ''))
          int.parse(f.getAttribute('numFmtId') ?? '0'),
    };
    bool isDate(int id) =>
        (id >= 14 && id <= 22) || (id >= 45 && id <= 47) || custom.contains(id);
    final xfs = doc.findAllElements('cellXfs').firstOrNull;
    if (xfs == null) return const {};
    return {
      for (final (i, xf) in xfs.findElements('xf').indexed)
        if (isDate(int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0)) i,
    };
  }

  static bool _looksLikeDate(String code) {
    // Quita textos entre comillas y colores: "[Red]0.00" no es fecha.
    final clean = code
        .replaceAll(RegExp(r'"[^"]*"'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .toLowerCase();
    return clean.contains('d') || clean.contains('y') || clean.contains('m');
  }
}
