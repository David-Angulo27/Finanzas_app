import 'dart:convert';

/// CSV según RFC 4180 (comillas dobles para campos con separador, comillas
/// o saltos de línea). Sin dependencias externas.
abstract final class Csv {
  /// Excel en español (Colombia) usa `;` porque la coma es el separador
  /// decimal: así el archivo se abre en columnas con doble clic.
  static const excelDelimiter = ';';

  /// Marca BOM: Excel la necesita para leer bien tildes y "ñ" en UTF-8.
  static const _bom = '﻿';

  static String encode(
    List<List<String>> rows, {
    String delimiter = excelDelimiter,
    bool withBom = true,
  }) {
    final buffer = StringBuffer(withBom ? _bom : '');
    for (final row in rows) {
      buffer
        ..writeAll(row.map((c) => _quote(c, delimiter)), delimiter)
        ..write('\r\n');
    }
    return buffer.toString();
  }

  static String _quote(String cell, String delimiter) {
    final needs =
        cell.contains(delimiter) ||
        cell.contains('"') ||
        cell.contains('\n') ||
        cell.contains('\r');
    return needs ? '"${cell.replaceAll('"', '""')}"' : cell;
  }

  /// Lee bytes de un archivo: UTF-8 (con o sin BOM) y, si no es UTF-8
  /// válido, Latin-1 (archivos viejos de Excel o de bancos).
  static List<List<String>> decodeBytes(List<int> bytes) {
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    return decode(text);
  }

  /// Interpreta texto CSV. Si no se indica [delimiter], lo detecta entre
  /// `;`, `,` y tabulador según la primera línea. Omite filas vacías.
  static List<List<String>> decode(String text, {String? delimiter}) {
    if (text.startsWith(_bom)) text = text.substring(1);
    final sep = delimiter ?? detectDelimiter(text);
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    var i = 0;

    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    void endRow() {
      endCell();
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    }

    while (i < text.length) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
        } else {
          cell.write(ch);
        }
        i++;
        continue;
      }
      if (ch == '"' && cell.isEmpty) {
        inQuotes = true;
      } else if (ch == sep) {
        endCell();
      } else if (ch == '\r' || ch == '\n') {
        endRow();
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      } else {
        cell.write(ch);
      }
      i++;
    }
    if (cell.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }

  /// El separador más frecuente fuera de comillas en la primera línea.
  static String detectDelimiter(String text) {
    final end = text.indexOf('\n');
    final firstLine = end < 0 ? text : text.substring(0, end);
    var inQuotes = false;
    final counts = {';': 0, ',': 0, '\t': 0};
    for (final ch in firstLine.split('')) {
      if (ch == '"') inQuotes = !inQuotes;
      if (!inQuotes && counts.containsKey(ch)) counts[ch] = counts[ch]! + 1;
    }
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    return best.value == 0 ? excelDelimiter : best.key;
  }
}
